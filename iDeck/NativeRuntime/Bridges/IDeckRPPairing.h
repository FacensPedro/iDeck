// SPDX-License-Identifier: GPL-3.0-or-later
// Ported from Madeira's MadeiraRPPairing.h (the pairing part).
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
//
// On-device remote pairing (iOS 27 and later): rust/ideck-rppairing, linked as
// libideck_rppairing.a. Keep in step with rust/ideck-rppairing/src/lib.rs.

#ifndef IDECK_RPPAIRING_H
#define IDECK_RPPAIRING_H

#include <stddef.h>
#include <stdint.h>

typedef struct IDeckRPPairing IDeckRPPairing;
typedef void (*IDeckRPPairingPinCallback)(const char *pin, void *context);

/// New host identity and a listener on all IPv4 interfaces. NULL on failure,
/// with *error set (free with ideck_rppairing_string_free).
IDeckRPPairing *ideck_rppairing_new(const char *name, char **error);
uint16_t ideck_rppairing_port(const IDeckRPPairing *session);
/// The Bonjour instance name to publish; owned by the session.
const char *ideck_rppairing_service_name(const IDeckRPPairing *session);
size_t ideck_rppairing_txt_count(const IDeckRPPairing *session);
const char *ideck_rppairing_txt_key(const IDeckRPPairing *session, size_t index);
const char *ideck_rppairing_txt_value(const IDeckRPPairing *session, size_t index);
/// Blocks until paired (0), failed (1, *error set) or cancelled (2). On success
/// *out_plist/*out_len hold the RPPairing plist (ideck_rppairing_bytes_free)
/// and *out_device_name the device's name (ideck_rppairing_string_free).
int32_t ideck_rppairing_accept(const IDeckRPPairing *session,
                               IDeckRPPairingPinCallback pin_callback, void *pin_context,
                               uint8_t **out_plist, size_t *out_len,
                               char **out_device_name, char **error);
/// Ends a running or future accept with 2. Any thread.
void ideck_rppairing_cancel(const IDeckRPPairing *session);
/// Only after accept has returned (or was never called).
void ideck_rppairing_free(IDeckRPPairing *session);
void ideck_rppairing_bytes_free(uint8_t *bytes, size_t len);
void ideck_rppairing_string_free(char *string);

#endif
