// RarExtract.h -- iDeck: every file of a .rar archive (console games, emulators).
// Built on RARLAB's free UnRAR source (iDeck/ThirdParty/unrar, see its license.txt).
#ifndef IDECK_RAR_EXTRACT_H
#define IDECK_RAR_EXTRACT_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

/// Every file of `archive` into `output_dir`, keeping its folders. A RAR that is not
/// solid is unpacked by several threads at once (each takes its own share of the
/// files); a solid one by one, as its format requires. Progress goes to the same
/// counters as .zip and .7z. Returns 0, or -1 with a message in `error`.
int ideck_rar_extract_all(const char *archive, const char *output_dir, char *error, size_t error_size);

#ifdef __cplusplus
}
#endif
#endif
