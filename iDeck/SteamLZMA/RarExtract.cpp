// RarExtract.cpp -- iDeck: unpacks a .rar through the UnRAR library interface.
// Paths are checked here as for .zip: nothing absolute, no "..", nothing outside the
// destination. Encrypted and multi-volume archives are reported, not guessed at.

#include "RarExtract.h"
extern "C" {
#include "../NativeRuntime/Bridges/ZipNative.h"
}

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <atomic>
#include <mutex>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

#ifndef _UNIX
#define _UNIX
#endif
#include "../ThirdParty/unrar/dll.hpp"

namespace {

struct Item {
    std::wstring name;
    unsigned long long size = 0;
    bool directory = false;
};

struct Shared {
    std::mutex lock;
    std::string error;
    std::atomic<bool> failed{false};
    void fail(const std::string &message) {
        std::lock_guard<std::mutex> guard(lock);
        if (error.empty()) error = message;
        failed = true;
    }
};

std::wstring wide(const std::string &utf8) {
    std::wstring out;
    size_t i = 0;
    while (i < utf8.size()) {
        unsigned char c = (unsigned char)utf8[i];
        unsigned int cp = c;
        size_t extra = 0;
        if (c >= 0xF0) { cp = c & 0x07; extra = 3; }
        else if (c >= 0xE0) { cp = c & 0x0F; extra = 2; }
        else if (c >= 0xC0) { cp = c & 0x1F; extra = 1; }
        for (size_t k = 1; k <= extra && i + k < utf8.size(); k++) cp = (cp << 6) | ((unsigned char)utf8[i + k] & 0x3F);
        i += extra + 1;
        out.push_back((wchar_t)cp);
    }
    return out;
}

std::string narrow(const std::wstring &text) {
    std::string out;
    for (wchar_t w : text) {
        unsigned int cp = (unsigned int)w;
        if (cp < 0x80) out.push_back((char)cp);
        else if (cp < 0x800) { out.push_back((char)(0xC0 | (cp >> 6))); out.push_back((char)(0x80 | (cp & 0x3F))); }
        else if (cp < 0x10000) { out.push_back((char)(0xE0 | (cp >> 12))); out.push_back((char)(0x80 | ((cp >> 6) & 0x3F))); out.push_back((char)(0x80 | (cp & 0x3F))); }
        else { out.push_back((char)(0xF0 | (cp >> 18))); out.push_back((char)(0x80 | ((cp >> 12) & 0x3F))); out.push_back((char)(0x80 | ((cp >> 6) & 0x3F))); out.push_back((char)(0x80 | (cp & 0x3F))); }
    }
    return out;
}

bool safe(const std::wstring &name) {
    if (name.empty() || name[0] == L'/' || name[0] == L'\\') return false;
    if (name.size() > 1 && name[1] == L':') return false;
    size_t start = 0;
    while (start <= name.size()) {
        size_t end = name.find_first_of(L"/\\", start);
        if (end == std::wstring::npos) end = name.size();
        if (name.compare(start, end - start, L"..") == 0) return false;
        start = end + 1;
    }
    return true;
}

const char *reason(int code) {
    switch (code) {
        case ERAR_NO_MEMORY: return "not enough memory";
        case ERAR_BAD_DATA: return "damaged data";
        case ERAR_BAD_ARCHIVE: return "not a RAR archive or damaged";
        case ERAR_UNKNOWN_FORMAT: return "unknown RAR format";
        case ERAR_EOPEN: return "cannot open";
        case ERAR_ECREATE: return "cannot create the file";
        case ERAR_EREAD: return "read error";
        case ERAR_EWRITE: return "write error: storage full or not writable";
        case ERAR_MISSING_PASSWORD: return "encrypted (password needed)";
        case ERAR_BAD_PASSWORD: return "encrypted (password wrong)";
        case ERAR_LARGE_DICT: return "its dictionary is too large for this device";
        default: return "unpack error";
    }
}

int CALLBACK onEvent(UINT message, LPARAM user, LPARAM p1, LPARAM p2) {
    Shared *shared = (Shared *)user;
    switch (message) {
        case UCM_PROCESSDATA:
            if (shared->failed) return -1;
            ideck_unpack_progress_add((unsigned long long)p2);
            return 1;
        case UCM_NEEDPASSWORD:
        case UCM_NEEDPASSWORDW:
            shared->fail("the RAR is encrypted (password needed)");
            return -1;
        case UCM_CHANGEVOLUME:
        case UCM_CHANGEVOLUMEW:
            // RAR_VOL_NOTIFY (1): the next part was found; RAR_VOL_ASK (0): it is missing.
            if (p2 == 1) return 1;
            shared->fail("the RAR has several parts and one is missing next to it: put all the parts in one folder and pick the first");
            return -1;
        case UCM_LARGEDICT:
            return 1;
        default:
            return 0;
    }
}

HANDLE openArchive(const std::wstring &path, unsigned int mode, Shared *shared, unsigned int *flags, std::string &error) {
    std::wstring copy = path;
    RAROpenArchiveDataEx data;
    memset(&data, 0, sizeof data);
    data.ArcNameW = &copy[0];
    data.OpenMode = mode;
    data.Callback = onEvent;
    data.UserData = (LPARAM)shared;
    HANDLE handle = RAROpenArchiveEx(&data);
    if (!handle || data.OpenResult != ERAR_SUCCESS) {
        error = std::string("the RAR could not be opened (") + reason(data.OpenResult) + ")";
        if (handle) RARCloseArchive(handle);
        return nullptr;
    }
    if (flags) *flags = data.Flags;
    return handle;
}

}  // namespace

int ideck_rar_extract_all(const char *archive, const char *output_dir, char *error, size_t error_size) {
    auto report = [&](const std::string &message) {
        if (error && error_size) snprintf(error, error_size, "%s", message.c_str());
        return -1;
    };
    Shared shared;
    std::wstring arc = wide(archive), dest = wide(output_dir);
    if (!dest.empty() && dest.back() != L'/') dest.push_back(L'/');

    // Pass 1: the list (names, sizes, solid or not).
    unsigned int flags = 0;
    std::string openError;
    HANDLE handle = openArchive(arc, RAR_OM_LIST_INCSPLIT, &shared, &flags, openError);
    if (!handle) return report(openError);
    std::vector<Item> items;
    unsigned long long total = 0;
    bool encrypted = false;
    int code;
    static thread_local RARHeaderDataEx header;
    while ((code = RARReadHeaderEx(handle, &header)) == ERAR_SUCCESS) {
        Item item;
        item.name = header.FileNameW;
        item.size = ((unsigned long long)header.UnpSizeHigh << 32) | header.UnpSize;
        item.directory = (header.Flags & RHDF_DIRECTORY) != 0;
        if (header.Flags & RHDF_ENCRYPTED) encrypted = true;
        if (!safe(item.name)) { RARCloseArchive(handle); return report("the RAR has an unsafe path: " + narrow(item.name).substr(0, 160)); }
        if (!item.directory) total += item.size;
        items.push_back(item);
        if (RARProcessFileW(handle, RAR_SKIP, nullptr, nullptr) != ERAR_SUCCESS) break;
    }
    RARCloseArchive(handle);
    if (code != ERAR_END_ARCHIVE && code != ERAR_SUCCESS)
        return report(std::string("the RAR is damaged (") + reason(code) + ")");
    if (!shared.error.empty()) return report(shared.error);
    if (encrypted || (flags & ROADF_ENCHEADERS)) return report("the RAR is encrypted (password needed): iDeck cannot open it");
    if (items.empty()) return report("the RAR has no files");
    ideck_unpack_progress_add_total(total);

    bool solid = (flags & ROADF_SOLID) != 0;
    long cores = sysconf(_SC_NPROCESSORS_ONLN);
    size_t workers = solid ? 1 : (size_t)std::max<long>(1, std::min<long>(4, cores - 1));
    workers = std::min(workers, items.size());

    // A share per worker, biggest files first onto the lightest worker.
    std::vector<size_t> order(items.size());
    for (size_t i = 0; i < order.size(); i++) order[i] = i;
    std::sort(order.begin(), order.end(), [&](size_t a, size_t b) { return items[a].size > items[b].size; });
    std::vector<std::vector<bool>> mine(workers, std::vector<bool>(items.size(), false));
    std::vector<unsigned long long> load(workers, 0);
    for (size_t index : order) {
        size_t w = (size_t)(std::min_element(load.begin(), load.end()) - load.begin());
        mine[w][index] = true;
        load[w] += items[index].size + 1;
    }

    auto run = [&](size_t w) {
        std::string err;
        HANDLE h = openArchive(arc, RAR_OM_EXTRACT, &shared, nullptr, err);
        if (!h) { shared.fail(err); return; }
        std::vector<char> storage(sizeof(RARHeaderDataEx), 0);
        RARHeaderDataEx &local = *reinterpret_cast<RARHeaderDataEx *>(storage.data());
        size_t index = 0;
        int result;
        while (!shared.failed && (result = RARReadHeaderEx(h, &local)) == ERAR_SUCCESS) {
            bool take = solid || (index < items.size() && mine[w][index]);
            int status = RARProcessFileW(h, take ? RAR_EXTRACT : RAR_SKIP, &dest[0], nullptr);
            if (status != ERAR_SUCCESS) {
                if (!shared.failed) shared.fail(std::string("the RAR is damaged at ") + narrow(local.FileNameW).substr(0, 80) + " (" + reason(status) + ")");
                break;
            }
            index++;
        }
        RARCloseArchive(h);
    };
    if (workers == 1) run(0);
    else {
        std::vector<std::thread> pool;
        for (size_t w = 0; w < workers; w++) pool.emplace_back(run, w);
        for (auto &t : pool) t.join();
    }
    if (shared.failed) return report(shared.error.empty() ? "the RAR could not be unpacked" : shared.error);
    return 0;
}
