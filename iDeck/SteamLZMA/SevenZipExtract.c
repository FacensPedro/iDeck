// SevenZipExtract.c -- iDeck: one file out of a .7z archive, using the public-domain
// 7-Zip C decoder (LZMA, LZMA2, BCJ/BCJ2, ARM64 and delta filters; no PPMd, no AES).
#include "Precomp.h"
#include "SevenZipExtract.h"

#include <errno.h>
#include <stdlib.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <pthread.h>

#include "7z.h"
#include "7zAlloc.h"
#include "7zCrc.h"
#include "7zFile.h"

#define kInputBufSize ((size_t)1 << 18)
#define kNameCap 4096

static const ISzAlloc g_Alloc = { SzAlloc, SzFree };
static const ISzAlloc g_AllocTemp = { SzAllocTemp, SzFreeTemp };

static void say(char *error, size_t size, const char *text) {
    if (error && size) snprintf(error, size, "%s", text);
}

/* Whether a UTF-16 name's extension is in the comma-separated list. */
static int ext_allowed(const UInt16 *name, size_t len, const char *extensions) {
    if (!extensions || !*extensions) return 1;
    size_t dot = len;
    for (size_t i = len; i > 0; i--) if (name[i - 1] == '.') { dot = i; break; }
    if (dot == len) return 0;
    char ext[16]; size_t n = 0;
    for (size_t i = dot; i < len && n < sizeof ext - 1; i++) {
        UInt16 c = name[i];
        if (c >= 'A' && c <= 'Z') c += 32;
        if (c > 127) return 0;
        ext[n++] = (char)c;
    }
    ext[n] = 0;
    const char *p = extensions;
    while (*p) {
        const char *end = strchr(p, ',');
        size_t l = end ? (size_t)(end - p) : strlen(p);
        if (l == n && strncmp(p, ext, n) == 0) return 1;
        if (!end) break;
        p = end + 1;
    }
    return 0;
}

typedef struct {
    CFileInStream file;
    CLookToRead2 look;
    CSzArEx db;
    int fileOpen, dbInit;
} Archive;

static SRes archive_open(Archive *a, const char *path) {
    memset(a, 0, sizeof *a);
    if (InFile_Open(&a->file.file, path)) return SZ_ERROR_READ;
    a->fileOpen = 1;
    FileInStream_CreateVTable(&a->file);
    a->file.wres = 0;
    LookToRead2_CreateVTable(&a->look, False);
    a->look.buf = (Byte *)ISzAlloc_Alloc(&g_Alloc, kInputBufSize);
    if (!a->look.buf) return SZ_ERROR_MEM;
    a->look.bufSize = kInputBufSize;
    a->look.realStream = &a->file.vt;
    LookToRead2_INIT(&a->look)
    CrcGenerateTable();
    SzArEx_Init(&a->db);
    a->dbInit = 1;
    return SzArEx_Open(&a->db, &a->look.vt, &g_Alloc, &g_AllocTemp);
}

static void archive_close(Archive *a) {
    if (a->dbInit) SzArEx_Free(&a->db, &g_Alloc);
    if (a->look.buf) ISzAlloc_Free(&g_Alloc, a->look.buf);
    if (a->fileOpen) File_Close(&a->file.file);
}

/* Sizes outside [min_size, max_size] are skipped (max_size 0: no upper limit). */
static UInt64 g_min_size = 0, g_max_size = 0;

static long pick(const CSzArEx *db, const char *extensions, UInt16 *name) {
    long best = -1; UInt64 bestSize = 0;
    for (UInt32 i = 0; i < db->NumFiles; i++) {
        if (SzArEx_IsDir(db, i)) continue;
        size_t len = SzArEx_GetFileNameUtf16(db, i, NULL);
        if (len == 0 || len > kNameCap) continue;
        SzArEx_GetFileNameUtf16(db, i, name);
        if (!ext_allowed(name, len - 1, extensions)) continue;
        UInt64 size = SzArEx_GetFileSize(db, i);
        if (size < g_min_size || (g_max_size && size > g_max_size)) continue;
        if (best < 0 || size > bestSize) { best = (long)i; bestSize = size; }
    }
    return best;
}

/* UTF-16 to UTF-8, keeping only the last path component. */
static void base_name_utf8(const UInt16 *s, char *out, size_t cap) {
    size_t start = 0;
    for (size_t i = 0; s[i]; i++) if (s[i] == '/' || s[i] == '\\') start = i + 1;
    size_t o = 0;
    for (size_t i = start; s[i] && o + 4 < cap; i++) {
        UInt32 c = s[i];
        if (c >= 0xD800 && c < 0xDC00 && s[i + 1] >= 0xDC00 && s[i + 1] < 0xE000) {
            c = 0x10000 + ((c - 0xD800) << 10) + (s[i + 1] - 0xDC00); i++;
        }
        if (c < 0x80) out[o++] = (char)c;
        else if (c < 0x800) { out[o++] = (char)(0xC0 | (c >> 6)); out[o++] = (char)(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) { out[o++] = (char)(0xE0 | (c >> 12)); out[o++] = (char)(0x80 | ((c >> 6) & 0x3F)); out[o++] = (char)(0x80 | (c & 0x3F)); }
        else { out[o++] = (char)(0xF0 | (c >> 18)); out[o++] = (char)(0x80 | ((c >> 12) & 0x3F)); out[o++] = (char)(0x80 | ((c >> 6) & 0x3F)); out[o++] = (char)(0x80 | (c & 0x3F)); }
    }
    out[o] = 0;
}

/* While a folder decodes into the file mapping, its dirty pages are written to
 * storage every half second: written pages become clean and iOS can drop them, so
 * a multi-GB image does not count as resident memory (3.3: the app was killed). */
typedef struct { void *map; size_t size; volatile int done; } Flusher;

static void *flush_loop(void *arg) {
    Flusher *f = (Flusher *)arg;
    while (!f->done) {
        msync(f->map, f->size, MS_ASYNC);
        usleep(500000);
    }
    return NULL;
}

static const char *describe(SRes res) {
    switch (res) {
    case SZ_ERROR_UNSUPPORTED: return "This .7z uses a compression method iDeck cannot unpack (LZMA and LZMA2 are supported).";
    case SZ_ERROR_MEM: return "Not enough memory to unpack this .7z.";
    case SZ_ERROR_CRC: return "The .7z file is damaged (checksum error).";
    case SZ_ERROR_READ: return "The .7z file could not be read.";
    case SZ_ERROR_WRITE: return "The unpacked game could not be written.";
    default: return "The .7z file could not be unpacked.";
    }
}

int ideck_7z_largest_name(const char *archive, const char *extensions,
                          char *name, size_t name_size, char *error, size_t error_size) {
    UInt16 *utf16 = (UInt16 *)malloc(kNameCap * sizeof(UInt16));
    if (!utf16) { say(error, error_size, describe(SZ_ERROR_MEM)); return -1; }
    Archive a;
    SRes res = archive_open(&a, archive);
    long index = res == SZ_OK ? pick(&a.db, extensions, utf16) : -1;
    if (index >= 0) {
        SzArEx_GetFileNameUtf16(&a.db, (UInt32)index, utf16);
        base_name_utf8(utf16, name, name_size);
    }
    archive_close(&a);
    free(utf16);
    if (res != SZ_OK) { say(error, error_size, describe(res)); return -1; }
    if (index < 0) { say(error, error_size, "The .7z file has no game iDeck can use."); return -1; }
    return 0;
}

int ideck_7z_extract_largest(const char *archive, const char *extensions,
                             const char *output, char *error, size_t error_size) {
    UInt16 *utf16 = (UInt16 *)malloc(kNameCap * sizeof(UInt16));
    if (!utf16) { say(error, error_size, describe(SZ_ERROR_MEM)); return -1; }
    Archive a;
    SRes res = archive_open(&a, archive);
    if (res != SZ_OK) { archive_close(&a); free(utf16); say(error, error_size, describe(res)); return -1; }
    long index = pick(&a.db, extensions, utf16);
    free(utf16);
    if (index < 0) { archive_close(&a); say(error, error_size, "The .7z file has no game iDeck can use."); return -1; }

    const CSzArEx *db = &a.db;
    UInt32 folder = db->FileToFolder[index];
    UInt64 fileSize = SzArEx_GetFileSize(db, (UInt32)index);
    int fd = open(output, O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) { archive_close(&a); say(error, error_size, describe(SZ_ERROR_WRITE)); return -1; }
    res = SZ_OK;
    if (folder != (UInt32)-1 && fileSize > 0) {
        UInt64 unpackSize = SzAr_GetFolderUnpackSize(&db->db, folder);
        UInt64 offset = 0;
        for (UInt32 i = db->FolderToFile[folder]; i < (UInt32)index; i++) offset += SzArEx_GetFileSize(db, i);
        /* The whole folder is decoded into a file-backed mapping: the kernel writes
           its pages to storage instead of holding a multi-GB buffer in memory. */
        int single = offset == 0 && unpackSize == fileSize;
        char scratch[4096];
        int target = fd;
        if (!single) {
            snprintf(scratch, sizeof scratch, "%s.folder", output);
            target = open(scratch, O_RDWR | O_CREAT | O_TRUNC, 0600);
        }
        if (target < 0 || ftruncate(target, (off_t)unpackSize) != 0) {
            res = SZ_ERROR_WRITE;
        } else {
            void *map = mmap(NULL, (size_t)unpackSize, PROT_READ | PROT_WRITE, MAP_SHARED, target, 0);
            if (map == MAP_FAILED) {
                res = SZ_ERROR_MEM;
            } else {
                /* SzAr_DecodeFolder adds the block's own pack position (7zDec.c). */
                UInt64 start = db->dataPos;
                Flusher flusher = { map, (size_t)unpackSize, 0 };
                pthread_t flushThread;
                int flushing = pthread_create(&flushThread, NULL, flush_loop, &flusher) == 0;
                res = SzAr_DecodeFolder(&db->db, folder, &a.look.vt, start, (Byte *)map, (size_t)unpackSize, &g_AllocTemp);
                flusher.done = 1;
                if (flushing) pthread_join(flushThread, NULL);
                msync(map, (size_t)unpackSize, MS_SYNC);
                if (res == SZ_OK && SzBitWithVals_Check(&db->CRCs, (UInt32)index) &&
                    CrcCalc((const Byte *)map + offset, (size_t)fileSize) != db->CRCs.Vals[index])
                    res = SZ_ERROR_CRC;
                if (res == SZ_OK && !single) {
                    const Byte *p = (const Byte *)map + offset;
                    UInt64 left = fileSize;
                    while (left > 0) {
                        ssize_t w = write(fd, p, left > ((UInt64)1 << 24) ? ((size_t)1 << 24) : (size_t)left);
                        if (w <= 0) { res = SZ_ERROR_WRITE; break; }
                        p += w; left -= (UInt64)w;
                    }
                }
                munmap(map, (size_t)unpackSize);
            }
        }
        if (!single && target >= 0) { close(target); unlink(scratch); }
    }
    close(fd);
    archive_close(&a);
    if (res != SZ_OK) { unlink(output); say(error, error_size, describe(res)); return -1; }
    return 0;
}

int ideck_7z_extract_sized(const char *archive, const char *extensions,
                           unsigned long long min_size, unsigned long long max_size,
                           const char *output, char *error, size_t error_size) {
    g_min_size = min_size; g_max_size = max_size;
    int result = ideck_7z_extract_largest(archive, extensions, output, error, error_size);
    g_min_size = 0; g_max_size = 0;
    return result;
}

/* Makes every folder of `path` below `root` (path relative, '/' separated). */
static int make_parents(const char *path) {
    char buf[kNameCap * 4];
    snprintf(buf, sizeof buf, "%s", path);
    for (char *p = buf + 1; *p; p++) {
        if (*p == '/') { *p = 0; mkdir(buf, 0755); *p = '/'; }
    }
    return 0;
}

/* UTF-16 to UTF-8 keeping the folders, with '\\' as '/' and no ".." part. */
static int relative_utf8(const UInt16 *s, char *out, size_t cap) {
    size_t o = 0;
    for (size_t i = 0; s[i] && o + 4 < cap; i++) {
        UInt32 c = s[i];
        if (c == '\\') c = '/';
        if (c >= 0xD800 && c < 0xDC00 && s[i + 1] >= 0xDC00 && s[i + 1] < 0xE000) {
            c = 0x10000 + ((c - 0xD800) << 10) + (s[i + 1] - 0xDC00); i++;
        }
        if (c < 0x80) out[o++] = (char)c;
        else if (c < 0x800) { out[o++] = (char)(0xC0 | (c >> 6)); out[o++] = (char)(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) { out[o++] = (char)(0xE0 | (c >> 12)); out[o++] = (char)(0x80 | ((c >> 6) & 0x3F)); out[o++] = (char)(0x80 | (c & 0x3F)); }
        else { out[o++] = (char)(0xF0 | (c >> 18)); out[o++] = (char)(0x80 | ((c >> 12) & 0x3F)); out[o++] = (char)(0x80 | ((c >> 6) & 0x3F)); out[o++] = (char)(0x80 | (c & 0x3F)); }
    }
    out[o] = 0;
    if (out[0] == '/' || strstr(out, "../") || strcmp(out, "..") == 0 ||
        (o >= 3 && strcmp(out + o - 3, "/..") == 0)) return -1;
    return 0;
}

int ideck_7z_extract_all(const char *archive, const char *output_dir, char *error, size_t error_size) {
    UInt16 *utf16 = (UInt16 *)malloc(kNameCap * sizeof(UInt16));
    char *relative = (char *)malloc(kNameCap * 4);
    char *path = (char *)malloc(kNameCap * 4 + 1024);
    if (!utf16 || !relative || !path) { free(utf16); free(relative); free(path); say(error, error_size, describe(SZ_ERROR_MEM)); return -1; }
    Archive a;
    SRes res = archive_open(&a, archive);
    const CSzArEx *db = &a.db;
    mkdir(output_dir, 0755);
    /* Folders and empty files first. */
    for (UInt32 i = 0; res == SZ_OK && i < db->NumFiles; i++) {
        size_t len = SzArEx_GetFileNameUtf16(db, i, NULL);
        if (len == 0 || len > kNameCap) continue;
        SzArEx_GetFileNameUtf16(db, i, utf16);
        if (relative_utf8(utf16, relative, kNameCap * 4) != 0) continue;
        snprintf(path, kNameCap * 4 + 1024, "%s/%s", output_dir, relative);
        make_parents(path);
        if (SzArEx_IsDir(db, i)) { mkdir(path, 0755); continue; }
        if (SzArEx_GetFileSize(db, i) == 0 || db->FileToFolder[i] == (UInt32)-1) {
            int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd >= 0) close(fd);
        }
    }
    /* Each solid block is decoded once into a file mapping (as in
       ideck_7z_extract_largest), then its files are written out. */
    char scratch[4096];
    snprintf(scratch, sizeof scratch, "%s/.ideck-7z-block", output_dir);
    for (UInt32 folder = 0; res == SZ_OK && folder < db->db.NumFolders; folder++) {
        UInt64 unpackSize = SzAr_GetFolderUnpackSize(&db->db, folder);
        if (unpackSize == 0) continue;
        int target = open(scratch, O_RDWR | O_CREAT | O_TRUNC, 0600);
        if (target < 0 || ftruncate(target, (off_t)unpackSize) != 0) { if (target >= 0) close(target); res = SZ_ERROR_WRITE; break; }
        void *map = mmap(NULL, (size_t)unpackSize, PROT_READ | PROT_WRITE, MAP_SHARED, target, 0);
        if (map == MAP_FAILED) { close(target); res = SZ_ERROR_MEM; break; }
        /* SzAr_DecodeFolder adds the block's own pack position (7zDec.c). */
                UInt64 start = db->dataPos;
        Flusher flusher = { map, (size_t)unpackSize, 0 };
        pthread_t flushThread;
        int flushing = pthread_create(&flushThread, NULL, flush_loop, &flusher) == 0;
        res = SzAr_DecodeFolder(&db->db, folder, &a.look.vt, start, (Byte *)map, (size_t)unpackSize, &g_AllocTemp);
        flusher.done = 1;
        if (flushing) pthread_join(flushThread, NULL);
        UInt64 offset = 0;
        for (UInt32 i = db->FolderToFile[folder]; res == SZ_OK && i < db->NumFiles && db->FileToFolder[i] == folder; i++) {
            UInt64 size = SzArEx_GetFileSize(db, i);
            const Byte *p = (const Byte *)map + offset;
            offset += size;
            if (SzArEx_IsDir(db, i)) continue;
            if (SzBitWithVals_Check(&db->CRCs, i) && CrcCalc(p, (size_t)size) != db->CRCs.Vals[i]) { res = SZ_ERROR_CRC; break; }
            size_t len = SzArEx_GetFileNameUtf16(db, i, NULL);
            if (len == 0 || len > kNameCap) continue;
            SzArEx_GetFileNameUtf16(db, i, utf16);
            if (relative_utf8(utf16, relative, kNameCap * 4) != 0) continue;
            snprintf(path, kNameCap * 4 + 1024, "%s/%s", output_dir, relative);
            make_parents(path);
            int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd < 0) { res = SZ_ERROR_WRITE; break; }
            UInt64 left = size;
            while (left > 0) {
                ssize_t w = write(fd, p, left > ((UInt64)1 << 24) ? ((size_t)1 << 24) : (size_t)left);
                if (w <= 0) { res = SZ_ERROR_WRITE; break; }
                p += w; left -= (UInt64)w;
            }
            close(fd);
        }
        munmap(map, (size_t)unpackSize);
        close(target);
        unlink(scratch);
    }
    archive_close(&a);
    free(utf16); free(relative); free(path);
    if (res != SZ_OK) { say(error, error_size, describe(res)); return -1; }
    return 0;
}

int ideck_7z_largest_name_sized(const char *archive, const char *extensions,
                                unsigned long long min_size, unsigned long long max_size,
                                char *name, size_t name_size, char *error, size_t error_size) {
    g_min_size = min_size; g_max_size = max_size;
    int result = ideck_7z_largest_name(archive, extensions, name, name_size, error, error_size);
    g_min_size = 0; g_max_size = 0;
    return result;
}
