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
#include "LzmaDec.h"
#include "Lzma2Dec.h"

#define kInputBufSize ((size_t)1 << 18)
#define kNameCap 4096

static const ISzAlloc g_Alloc = { SzAlloc, SzFree };
static const ISzAlloc g_AllocTemp = { SzAllocTemp, SzFreeTemp };

/* 3.3.1: the unpack progress lives in ZipNative.c (shared with .zip). */
extern void ideck_unpack_progress_add_total(unsigned long long total);
extern void ideck_unpack_progress_add(unsigned long long bytes);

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


/* ---- Streaming decode (3.3) ------------------------------------------------
 * A block (folder) coded with LZMA or LZMA2 alone, or stored, is decoded 4 MB at a
 * time and handed to a sink, which writes the files and checks their CRC as the
 * bytes go by: one pass, no file mapping (whose page faults, periodic msync over
 * the whole image and CRC read-back made the old path slow). Other blocks (BCJ,
 * BCJ2, ARM64, delta filters) keep the mapped path. */

#define kStreamOut ((size_t)4 << 20)
#define kMaxStreamDict ((UInt64)768 << 20)

typedef int (*BlockSink)(void *ctx, const Byte *data, size_t size);

/* 1: the block streams; 0: it needs the mapped path. */
static int block_streams(const CSzAr *p, UInt32 fi, CSzFolder *f, const Byte **props) {
    CSzData sd;
    const Byte *data = p->CodersData + p->FoCodersOffsets[fi];
    sd.Data = data;
    sd.Size = p->FoCodersOffsets[(size_t)fi + 1] - p->FoCodersOffsets[fi];
    if (SzGetNextFolderItem(f, &sd) != SZ_OK || sd.Size != 0) return 0;
    if (f->NumCoders != 1 || f->NumPackStreams != 1) return 0;
    UInt32 m = f->Coders[0].MethodID;
    *props = data + f->Coders[0].PropsOffset;
    if (m == 0) return 1;
    if (m == 0x30101) {
        if (f->Coders[0].PropsSize != 5) return 0;
        UInt32 dict = (UInt32)(*props)[1] | (UInt32)(*props)[2] << 8 | (UInt32)(*props)[3] << 16 | (UInt32)(*props)[4] << 24;
        return dict <= kMaxStreamDict;
    }
    if (m == 0x21) {
        if (f->Coders[0].PropsSize != 1 || (*props)[0] > 40) return 0;
        Byte prop = (*props)[0];
        UInt64 dict = prop == 40 ? 0xFFFFFFFFull : ((UInt64)(2 | (prop & 1)) << (prop / 2 + 11));
        return dict <= kMaxStreamDict;
    }
    return 0;
}

static SRes stream_block(const CSzArEx *db, ILookInStreamPtr look, UInt32 fi, BlockSink sink, void *ctx) {
    const CSzAr *p = &db->db;
    CSzFolder f;
    const Byte *props = NULL;
    if (!block_streams(p, fi, &f, &props)) return SZ_ERROR_UNSUPPORTED;
    UInt32 method = f.Coders[0].MethodID;
    UInt32 packIndex = p->FoStartPackStreamIndex[fi];
    UInt64 packLeft = p->PackPositions[packIndex + 1] - p->PackPositions[packIndex];
    UInt64 unpackLeft = SzAr_GetFolderUnpackSize(p, fi);
    RINOK(LookInStream_SeekTo(look, db->dataPos + p->PackPositions[packIndex]))
    Byte *out = (Byte *)malloc(kStreamOut);
    if (!out) return SZ_ERROR_MEM;
    CLzmaDec lzma; CLzma2Dec lzma2;
    LzmaDec_CONSTRUCT(&lzma)
    Lzma2Dec_CONSTRUCT(&lzma2)
    SRes res = SZ_OK;
    if (method == 0x30101) { res = LzmaDec_Allocate(&lzma, props, 5, &g_Alloc); if (res == SZ_OK) LzmaDec_Init(&lzma); }
    else if (method == 0x21) { res = Lzma2Dec_Allocate(&lzma2, props[0], &g_Alloc); if (res == SZ_OK) Lzma2Dec_Init(&lzma2); }
    while (res == SZ_OK && unpackLeft > 0) {
        const void *in = NULL;
        size_t inLen = (size_t)1 << 18;
        if (inLen > packLeft) inLen = (size_t)packLeft;
        res = ILookInStream_Look(look, &in, &inLen);
        if (res != SZ_OK) break;
        SizeT outLen = unpackLeft < kStreamOut ? (SizeT)unpackLeft : kStreamOut;
        SizeT used = inLen;
        if (method == 0) {
            if (outLen > used) outLen = used;
            memcpy(out, in, outLen);
            used = outLen;
        } else {
            ELzmaStatus status;
            ELzmaFinishMode finish = outLen == unpackLeft ? LZMA_FINISH_END : LZMA_FINISH_ANY;
            res = method == 0x30101
                ? LzmaDec_DecodeToBuf(&lzma, out, &outLen, (const Byte *)in, &used, finish, &status)
                : Lzma2Dec_DecodeToBuf(&lzma2, out, &outLen, (const Byte *)in, &used, finish, &status);
            if (res != SZ_OK) break;
        }
        if (used == 0 && outLen == 0) { res = SZ_ERROR_DATA; break; }
        res = ILookInStream_Skip(look, used);
        if (res != SZ_OK) break;
        packLeft -= used;
        unpackLeft -= outLen;
        if (outLen && !sink(ctx, out, outLen)) { res = SZ_ERROR_WRITE; break; }
        ideck_unpack_progress_add(outLen);
    }
    if (method == 0x30101) LzmaDec_Free(&lzma, &g_Alloc);
    else if (method == 0x21) Lzma2Dec_Free(&lzma2, &g_Alloc);
    free(out);
    return res;
}

static int write_all(int fd, const Byte *p, size_t left) {
    while (left > 0) {
        ssize_t w = write(fd, p, left > ((size_t)1 << 24) ? ((size_t)1 << 24) : left);
        if (w <= 0) return 0;
        p += w; left -= (size_t)w;
    }
    return 1;
}

/* The one file ideck_7z_extract_largest wants: the bytes of [offset, offset+size). */
typedef struct { int fd; UInt64 position, offset, size; UInt32 crc; } RangeSink;

static int range_sink(void *c, const Byte *data, size_t size) {
    RangeSink *r = (RangeSink *)c;
    UInt64 start = r->position, end = r->position + size;
    r->position = end;
    if (end <= r->offset || start >= r->offset + r->size) return 1;
    UInt64 from = start < r->offset ? r->offset - start : 0;
    UInt64 to = end > r->offset + r->size ? r->offset + r->size - start : size;
    r->crc = CrcUpdate(r->crc, data + from, (size_t)(to - from));
    return write_all(r->fd, data + from, (size_t)(to - from));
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
    CSzFolder probe; const Byte *probeProps = NULL;
    if (folder != (UInt32)-1 && fileSize > 0 && block_streams(&db->db, folder, &probe, &probeProps)) {
        /* 3.3: streamed, the file's CRC checked as it is written. */
        UInt64 offset = 0;
        for (UInt32 i = db->FolderToFile[folder]; i < (UInt32)index; i++) offset += SzArEx_GetFileSize(db, i);
        RangeSink sink = { fd, 0, offset, fileSize, CRC_INIT_VAL };
        /* The block is decoded from its start, so the bytes before the file count too. */
        ideck_unpack_progress_add_total(offset + fileSize);
        res = stream_block(db, &a.look.vt, folder, range_sink, &sink);
        if (res == SZ_OK && SzBitWithVals_Check(&db->CRCs, (UInt32)index) && CRC_GET_DIGEST(sink.crc) != db->CRCs.Vals[index])
            res = SZ_ERROR_CRC;
    } else if (folder != (UInt32)-1 && fileSize > 0) {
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
                ideck_unpack_progress_add_total(unpackSize);
                res = SzAr_DecodeFolder(&db->db, folder, &a.look.vt, start, (Byte *)map, (size_t)unpackSize, &g_AllocTemp);
                ideck_unpack_progress_add(unpackSize);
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

/* The files of one block, written as its bytes are decoded. */
typedef struct {
    const CSzArEx *db;
    const char *output_dir;
    UInt16 *utf16; char *relative; char *path;
    UInt32 file, end;         /* the block's files: [file, end) */
    UInt64 left;              /* bytes left in the current file */
    int fd;
    UInt32 crc;
    int failed;
} FilesSink;

static int files_open_next(FilesSink *s) {
    const CSzArEx *db = s->db;
    while (s->file < s->end) {
        UInt32 i = s->file;
        if (SzArEx_IsDir(db, i)) { s->file++; continue; }
        UInt64 size = SzArEx_GetFileSize(db, i);
        s->fd = -1;
        size_t len = SzArEx_GetFileNameUtf16(db, i, NULL);
        if (len > 0 && len <= kNameCap) {
            SzArEx_GetFileNameUtf16(db, i, s->utf16);
            if (relative_utf8(s->utf16, s->relative, kNameCap * 4) == 0) {
                snprintf(s->path, kNameCap * 4 + 1024, "%s/%s", s->output_dir, s->relative);
                make_parents(s->path);
                s->fd = open(s->path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
                if (s->fd < 0) return 0;
            }
        }
        s->left = size;
        s->crc = CRC_INIT_VAL;
        if (size > 0) return 1;
        if (s->fd >= 0) close(s->fd);
        s->fd = -1;
        s->file++;
    }
    return 1;
}

static int files_finish_current(FilesSink *s) {
    const CSzArEx *db = s->db;
    UInt32 i = s->file;
    if (s->fd >= 0) close(s->fd);
    s->fd = -1;
    s->file++;
    if (SzBitWithVals_Check(&db->CRCs, i) && CRC_GET_DIGEST(s->crc) != db->CRCs.Vals[i]) return 0;
    return files_open_next(s);
}

static int files_sink(void *c, const Byte *data, size_t size) {
    FilesSink *s = (FilesSink *)c;
    while (size > 0) {
        if (s->file >= s->end) return 1;          /* padding past the last file */
        size_t take = s->left < size ? (size_t)s->left : size;
        s->crc = CrcUpdate(s->crc, data, take);
        if (s->fd >= 0 && !write_all(s->fd, data, take)) return 0;
        data += take; size -= take; s->left -= take;
        if (s->left == 0 && !files_finish_current(s)) { s->failed = SZ_ERROR_CRC; return 0; }
    }
    return 1;
}

/* One block: streamed when it can be, else decoded into a mapped scratch file. */
static SRes extract_block(Archive *a, UInt32 folder, const char *output_dir, const char *scratch,
                          UInt16 *utf16, char *relative, char *path) {
    const CSzArEx *db = &a->db;
    UInt64 unpackSize = SzAr_GetFolderUnpackSize(&db->db, folder);
    if (unpackSize == 0) return SZ_OK;
    /* The block's files: up to where the next block's start (FolderToFile has
       NumFolders + 1 entries); empty files and folders in between take no bytes. */
    UInt32 first = db->FolderToFile[folder], end = db->FolderToFile[folder + 1];
    if (end > db->NumFiles || end < first) end = db->NumFiles;
    CSzFolder probe; const Byte *props = NULL;
    if (block_streams(&db->db, folder, &probe, &props)) {
        FilesSink sink = { db, output_dir, utf16, relative, path, first, end, 0, -1, CRC_INIT_VAL, 0 };
        /* Only this block's own files take its bytes. */
        while (sink.end > sink.file && db->FileToFolder[sink.end - 1] != folder) sink.end--;
        if (!files_open_next(&sink)) return SZ_ERROR_WRITE;
        SRes res = stream_block(db, &a->look.vt, folder, files_sink, &sink);
        if (sink.fd >= 0) close(sink.fd);
        if (res == SZ_ERROR_WRITE && sink.failed) res = sink.failed;
        if (res == SZ_OK && sink.file < sink.end) res = SZ_ERROR_DATA;
        return res;
    }
    int target = open(scratch, O_RDWR | O_CREAT | O_TRUNC, 0600);
    if (target < 0 || ftruncate(target, (off_t)unpackSize) != 0) { if (target >= 0) close(target); return SZ_ERROR_WRITE; }
    void *map = mmap(NULL, (size_t)unpackSize, PROT_READ | PROT_WRITE, MAP_SHARED, target, 0);
    if (map == MAP_FAILED) { close(target); unlink(scratch); return SZ_ERROR_MEM; }
    Flusher flusher = { map, (size_t)unpackSize, 0 };
    pthread_t flushThread;
    int flushing = pthread_create(&flushThread, NULL, flush_loop, &flusher) == 0;
    /* SzAr_DecodeFolder adds the block's own pack position (7zDec.c). */
    SRes res = SzAr_DecodeFolder(&db->db, folder, &a->look.vt, db->dataPos, (Byte *)map, (size_t)unpackSize, &g_AllocTemp);
    ideck_unpack_progress_add(unpackSize);
    flusher.done = 1;
    if (flushing) pthread_join(flushThread, NULL);
    FilesSink sink = { db, output_dir, utf16, relative, path, first, end, 0, -1, CRC_INIT_VAL, 0 };
    while (sink.end > sink.file && db->FileToFolder[sink.end - 1] != folder) sink.end--;
    if (res == SZ_OK && !files_open_next(&sink)) res = SZ_ERROR_WRITE;
    if (res == SZ_OK && !files_sink(&sink, (const Byte *)map, (size_t)unpackSize))
        res = sink.failed ? sink.failed : SZ_ERROR_WRITE;
    if (sink.fd >= 0) close(sink.fd);
    munmap(map, (size_t)unpackSize);
    close(target);
    unlink(scratch);
    return res;
}

typedef struct {
    const char *archive, *output_dir;
    volatile UInt32 next;
    UInt32 count;
    volatile SRes result;
    volatile int worker;
} AllJob;

static void *extract_worker(void *arg) {
    AllJob *job = (AllJob *)arg;
    int id = __atomic_fetch_add(&job->worker, 1, __ATOMIC_RELAXED);
    UInt16 *utf16 = (UInt16 *)malloc(kNameCap * sizeof(UInt16));
    char *relative = (char *)malloc(kNameCap * 4);
    char *path = (char *)malloc(kNameCap * 4 + 1024);
    char scratch[4096];
    snprintf(scratch, sizeof scratch, "%s/.ideck-7z-block-%d", job->output_dir, id);
    Archive a;
    SRes res = (utf16 && relative && path) ? archive_open(&a, job->archive) : SZ_ERROR_MEM;
    while (res == SZ_OK && job->result == SZ_OK) {
        UInt32 folder = __atomic_fetch_add(&job->next, 1, __ATOMIC_RELAXED);
        if (folder >= job->count) break;
        res = extract_block(&a, folder, job->output_dir, scratch, utf16, relative, path);
    }
    if (res != SZ_OK) { SRes ok = SZ_OK; __atomic_compare_exchange_n(&job->result, &ok, res, 0, __ATOMIC_RELAXED, __ATOMIC_RELAXED); }
    if (utf16 && relative && path) archive_close(&a);
    free(utf16); free(relative); free(path);
    return NULL;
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
    /* 3.3: blocks decode in parallel, one per thread (up to 4); one block alone, here. */
    UInt32 blocks = res == SZ_OK ? db->db.NumFolders : 0;
    for (UInt32 folder = 0; folder < blocks; folder++) ideck_unpack_progress_add_total(SzAr_GetFolderUnpackSize(&db->db, folder));
    long cpus = sysconf(_SC_NPROCESSORS_ONLN);
    int threads = (int)(cpus > 1 ? cpus - 1 : 1);
    if (threads > 4) threads = 4;
    if ((UInt32)threads > blocks) threads = (int)blocks;
    if (res == SZ_OK && threads > 1) {
        archive_close(&a);
        AllJob job = { archive, output_dir, 0, blocks, SZ_OK, 0 };
        pthread_t ids[4];
        int started = 0;
        for (int t = 0; t < threads; t++) if (pthread_create(&ids[t], NULL, extract_worker, &job) == 0) started++; else break;
        if (started == 0) extract_worker(&job);
        for (int t = 0; t < started; t++) pthread_join(ids[t], NULL);
        res = job.result;
    } else {
        char scratch[4096];
        snprintf(scratch, sizeof scratch, "%s/.ideck-7z-block", output_dir);
        for (UInt32 folder = 0; res == SZ_OK && folder < blocks; folder++)
            res = extract_block(&a, folder, output_dir, scratch, utf16, relative, path);
        archive_close(&a);
    }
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
