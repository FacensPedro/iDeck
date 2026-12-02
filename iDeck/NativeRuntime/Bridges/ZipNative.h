#ifndef IDECK_ZIP_NATIVE_H
#define IDECK_ZIP_NATIVE_H

#include <stddef.h>
#include <stdint.h>

/// Results of the ZIP entry writers.
enum {
    IDECK_ZIP_OK = 0,
    IDECK_ZIP_INVALID = 1,   /* corrupt stream or size mismatch */
    IDECK_ZIP_IO = 2         /* the file could not be written */
};

/// Inflates one raw-deflate ZIP entry (method 8) into an open file.
/// Fails unless exactly `expected_size` bytes come out, so a stream that
/// expands past its declared size (a ZIP bomb) stops at the limit.
int ideck_zip_inflate_to_fd(const uint8_t *src, size_t src_len, int fd, uint64_t expected_size);

/// Inflates a raw-deflate stream into memory. `*out_len` receives the bytes
/// produced. Returns IDECK_ZIP_OK only when the stream ends within `dst_cap`
/// bytes and, if `consumed` is not NULL, reports the input bytes it used.
int ideck_zip_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_cap,
                          size_t *out_len, size_t *consumed);

/// Writes a stored ZIP entry (method 0) into an open file.
int ideck_zip_write_to_fd(const uint8_t *src, size_t src_len, int fd);

/// 3.3.1: progress of the unpacking running now (.zip writes here, .7z in
/// SevenZipExtract.c), for "Importing ... 42%". Reset before an unpack; each entry point
/// adds the bytes it will write to the total, and every write adds to the done count.
void ideck_unpack_progress_reset(unsigned long long total);
void ideck_unpack_progress_add_total(unsigned long long total);
void ideck_unpack_progress_add(unsigned long long bytes);
void ideck_unpack_progress(unsigned long long *done, unsigned long long *total);

#endif
