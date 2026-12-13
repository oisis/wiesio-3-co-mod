#ifndef W3C_WNB_H
#define W3C_WNB_H

#include <stdbool.h>
#include <stdint.h>
#include <wchar.h>

/* C declarations of the WitcherNativeBridge ABI (the shipped header is C++ only).
 * Source: docs/re/native-bridge.md, API version 2. The WNB 2.0.2 binary exports exactly these names. */
#define WNB_API_VERSION 2

typedef void (*wnb_native_fn)(void *ctx, void *frame, void *result);

typedef uint32_t (*wnb_get_api_version_fn)(void);
typedef bool (*wnb_register_native_fn)(const char *name, wnb_native_fn impl);
typedef int (*wnb_read_int_parameter_fn)(void *frame);
typedef float (*wnb_read_float_parameter_fn)(void *frame);
typedef void (*wnb_return_void_fn)(void *frame);
typedef void (*wnb_return_float_fn)(void *frame, void *result, float value);
typedef void (*wnb_return_int_fn)(void *frame, void *result, int value);
typedef void (*wnb_return_name_from_string_fn)(void *frame, void *result, const wchar_t *value);

#endif
