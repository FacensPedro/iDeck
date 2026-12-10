// Hot loops of the IPA extractor (PrefixInstaller.swift, ZipExtractor):
// zlib raw inflate and plain writes straight from the memory-mapped archive
// into the destination file, without intermediate Data copies.
#include "ZipNative.h"

#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>
#include <zlib.h>

/* 3.3.1: progress of the unpacking running now, .zip (here) and .7z (SevenZipExtract.c). */
static volatile unsigned long long g_unpack_done = 0, g_unpack_total = 0;

void ideck_unpack_progress_reset(unsigned long long total) {
    __atomic_store_n(&g_unpack_done, 0, __ATOMIC_RELAXED);
    __atomic_store_n(&g_unpack_total, total, __ATOMIC_RELAXED);
}
void ideck_unpack_progress_add_total(unsigned long long total) { __atomic_fetch_add(&g_unpack_total, total, __ATOMIC_RELAXED); }
void ideck_unpack_progress_add(unsigned long long bytes) { __atomic_fetch_add(&g_unpack_done, bytes, __ATOMIC_RELAXED); }
void ideck_unpack_progress(unsigned long long *done, unsigned long long *total) {
    if (done) *done = __atomic_load_n(&g_unpack_done, __ATOMIC_RELAXED);
    if (total) *total = __atomic_load_n(&g_unpack_total, __ATOMIC_RELAXED);
}

static int write_all(int fd, const uint8_t *bytes, size_t length) {
    ideck_unpack_progress_add(length);
    while (length > 0) {
        ssize_t written = write(fd, bytes, length);
        if (written < 0) {
            if (errno == EINTR) continue;
            return IDECK_ZIP_IO;
        }
        bytes += written;
        length -= (size_t)written;
    }
    return IDECK_ZIP_OK;
}

int ideck_zip_write_to_fd(const uint8_t *src, size_t src_len, int fd) {
    if (!src && src_len) return IDECK_ZIP_INVALID;
    return write_all(fd, src, src_len);
}

/* 3.4: big entries inflate on this thread while a second thread writes the previous
 * block, so the decoder never waits for storage (and storage never waits for it). */
typedef struct {
    int fd;
    pthread_mutex_t lock;
    pthread_cond_t changed;
    uint8_t *block[2];
    size_t length[2];
    int full[2];
    int done;
    int failed;
} ZipPipe;

static void *zip_pipe_writer(void *arg) {
    ZipPipe *pipe = arg;
    int index = 0;
    for (;;) {
        pthread_mutex_lock(&pipe->lock);
        while (!pipe->full[index] && !pipe->done) pthread_cond_wait(&pipe->changed, &pipe->lock);
        if (!pipe->full[index]) { pthread_mutex_unlock(&pipe->lock); return NULL; }
        size_t length = pipe->length[index];
        pthread_mutex_unlock(&pipe->lock);
        if (!pipe->failed && write_all(pipe->fd, pipe->block[index], length) != IDECK_ZIP_OK) pipe->failed = 1;
        pthread_mutex_lock(&pipe->lock);
        pipe->full[index] = 0;
        pthread_cond_broadcast(&pipe->changed);
        pthread_mutex_unlock(&pipe->lock);
        index ^= 1;
    }
}

static int inflate_pipelined(const uint8_t *src, size_t src_len, int fd, uint64_t expected_size) {
    enum { BLOCK = 2 * 1024 * 1024 };
    ZipPipe pipe = {0};
    pipe.fd = fd;
    pipe.block[0] = malloc(BLOCK);
    pipe.block[1] = malloc(BLOCK);
    if (!pipe.block[0] || !pipe.block[1]) { free(pipe.block[0]); free(pipe.block[1]); return -2; }
    pthread_mutex_init(&pipe.lock, NULL);
    pthread_cond_init(&pipe.changed, NULL);
    pthread_t writer;
    if (pthread_create(&writer, NULL, zip_pipe_writer, &pipe) != 0) {
        free(pipe.block[0]); free(pipe.block[1]);
        return -2;   /* caller falls back to the single-thread loop */
    }
    z_stream stream = {0};
    int result = IDECK_ZIP_INVALID;
    if (inflateInit2(&stream, -MAX_WBITS) == Z_OK) {
        uint64_t produced_total = 0;
        const uint8_t *cursor = src;
        size_t remaining = src_len;
        int index = 0, ended = 0;
        while (!ended && !pipe.failed) {
            /* wait until this block is free, then fill it */
            pthread_mutex_lock(&pipe.lock);
            while (pipe.full[index]) pthread_cond_wait(&pipe.changed, &pipe.lock);
            pthread_mutex_unlock(&pipe.lock);
            size_t filled = 0;
            int bad = 0;
            while (filled < BLOCK) {
                if (stream.avail_in == 0 && remaining > 0) {
                    uInt take = remaining > 0x40000000u ? 0x40000000u : (uInt)remaining;
                    stream.next_in = (Bytef *)cursor; stream.avail_in = take; cursor += take; remaining -= take;
                }
                stream.next_out = pipe.block[index] + filled;
                stream.avail_out = (uInt)(BLOCK - filled);
                int status = inflate(&stream, Z_NO_FLUSH);
                if (status != Z_OK && status != Z_STREAM_END) { bad = 1; break; }
                size_t produced = (BLOCK - filled) - stream.avail_out;
                filled += produced;
                if (status == Z_STREAM_END) { ended = 1; break; }
                if (produced == 0 && stream.avail_in == 0 && remaining == 0) { bad = 1; break; }
            }
            produced_total += filled;
            if (bad || produced_total > expected_size) { result = IDECK_ZIP_INVALID; ended = 1; filled = produced_total > expected_size ? 0 : filled; }
            else if (ended) result = produced_total == expected_size ? IDECK_ZIP_OK : IDECK_ZIP_INVALID;
            if (filled) {
                pthread_mutex_lock(&pipe.lock);
                pipe.length[index] = filled;
                pipe.full[index] = 1;
                pthread_cond_broadcast(&pipe.changed);
                pthread_mutex_unlock(&pipe.lock);
                index ^= 1;
            }
        }
        inflateEnd(&stream);
    }
    pthread_mutex_lock(&pipe.lock);
    while (pipe.full[0] || pipe.full[1]) pthread_cond_wait(&pipe.changed, &pipe.lock);
    pipe.done = 1;
    pthread_cond_broadcast(&pipe.changed);
    pthread_mutex_unlock(&pipe.lock);
    pthread_join(writer, NULL);
    if (pipe.failed) result = IDECK_ZIP_IO;
    free(pipe.block[0]); free(pipe.block[1]);
    pthread_mutex_destroy(&pipe.lock);
    pthread_cond_destroy(&pipe.changed);
    return result;
}

int ideck_zip_inflate_to_fd(const uint8_t *src, size_t src_len, int fd, uint64_t expected_size) {
    if (expected_size == 0) return IDECK_ZIP_OK;
    if (!src || src_len == 0) return IDECK_ZIP_INVALID;
    if (expected_size >= (16u << 20)) {
        int piped = inflate_pipelined(src, src_len, fd, expected_size);
        if (piped != -2) return piped;
    }

    enum { CHUNK = 512 * 1024 };
    static __thread uint8_t out[CHUNK];
    z_stream stream = {0};
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return IDECK_ZIP_INVALID;

    uint64_t produced_total = 0;
    int result = IDECK_ZIP_INVALID;
    const uint8_t *cursor = src;
    size_t remaining = src_len;
    for (;;) {
        if (stream.avail_in == 0 && remaining > 0) {
            uInt take = remaining > 0x40000000u ? 0x40000000u : (uInt)remaining;
            stream.next_in = (Bytef *)cursor;
            stream.avail_in = take;
            cursor += take;
            remaining -= take;
        }
        stream.next_out = out;
        stream.avail_out = CHUNK;
        int status = inflate(&stream, Z_NO_FLUSH);
        if (status != Z_OK && status != Z_STREAM_END) break;
        size_t produced = CHUNK - stream.avail_out;
        if (produced) {
            produced_total += produced;
            if (produced_total > expected_size) break;      /* expands past its size */
            if (write_all(fd, out, produced) != IDECK_ZIP_OK) { result = IDECK_ZIP_IO; break; }
        }
        if (status == Z_STREAM_END) {
            result = produced_total == expected_size ? IDECK_ZIP_OK : IDECK_ZIP_INVALID;
            break;
        }
        if (produced == 0 && stream.avail_in == 0 && remaining == 0) break;  /* truncated */
    }
    inflateEnd(&stream);
    return result;
}

int ideck_zip_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_cap,
                          size_t *out_len, size_t *consumed) {
    if (out_len) *out_len = 0;
    if (consumed) *consumed = 0;
    if (src_len > UINT32_MAX || dst_cap > UINT32_MAX) return IDECK_ZIP_INVALID;
    z_stream stream = {0};
    if (inflateInit2(&stream, -15) != Z_OK) return IDECK_ZIP_INVALID;
    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    stream.next_out = dst;
    stream.avail_out = (uInt)dst_cap;
    int result = inflate(&stream, Z_FINISH);
    if (out_len) *out_len = (size_t)stream.total_out;
    if (consumed) *consumed = (size_t)stream.total_in;
    inflateEnd(&stream);
    return result == Z_STREAM_END ? IDECK_ZIP_OK : IDECK_ZIP_INVALID;
}
