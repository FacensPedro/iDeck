// SevenZipExtract.h -- iDeck: one file out of a .7z archive (console games).
#ifndef IDECK_SEVEN_ZIP_EXTRACT_H
#define IDECK_SEVEN_ZIP_EXTRACT_H
#include <stddef.h>

/// Extracts from `archive` the largest file whose extension (lower case, without
/// the dot) is in the comma-separated `extensions` ("" accepts any), writing it to
/// `output`. The data is decoded straight into a memory-mapped file, so a disc
/// image larger than the device's memory can come out of a solid archive.
/// Returns 0, or -1 with a message in `error`.
int ideck_7z_extract_largest(const char *archive, const char *extensions,
                             const char *output, char *error, size_t error_size);

/// The name of the file ideck_7z_extract_largest would pick (into `name`), or -1.
int ideck_7z_largest_name(const char *archive, const char *extensions,
                          char *name, size_t name_size, char *error, size_t error_size);
/// Like ideck_7z_extract_largest, among the files of min_size to max_size bytes
/// (max_size 0: no upper limit): an archive of a console's system files.
/// Not thread-safe (one call at a time).
int ideck_7z_extract_sized(const char *archive, const char *extensions,
                           unsigned long long min_size, unsigned long long max_size,
                           const char *output, char *error, size_t error_size);
/// The name ideck_7z_extract_sized would pick.
int ideck_7z_largest_name_sized(const char *archive, const char *extensions,
                                unsigned long long min_size, unsigned long long max_size,
                                char *name, size_t name_size, char *error, size_t error_size);

/// Every file of `archive` into `output_dir`, keeping its folders (an emulator
/// download, a PS3 game folder, a PS1 .cue with its .bin tracks). Solid blocks are
/// decoded through a file mapping, so large archives do not fill memory.
int ideck_7z_extract_all(const char *archive, const char *output_dir, char *error, size_t error_size);

#endif
