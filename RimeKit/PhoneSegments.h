#pragma once
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

// Read-only input. A successful result is a NUL-terminated ASCII spelling,
// 1 for a suggestion and 2 for strong evidence. A failed lookup returns 0.
/// Return up to four distinct single-edit readings, lexical scores and
/// edit kinds (1 missing, 2 transposition, 3 neighbour, 4 extra).
int SYPhoneRepairs(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input,
                   char * _Nonnull output, int capacity, int32_t * _Nonnull scores, int count);
int SYPhoneWholeWords(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input);
int SYPhoneSpatial(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input,
                   const uint8_t * _Nonnull taps, size_t count, char * _Nonnull output, int capacity);
// A separate path for an omitted key plus one or two measured edge hits.
// The output is exactly one byte longer than the original spelling.
int SYPhoneMixed(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input,
                 const uint8_t * _Nonnull taps, size_t count, char * _Nonnull output, int capacity);
int SYPhoneExactCost(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input);
int SYPhoneWord(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input,
                char * _Nonnull output, int capacity);
int SYPhoneSegments(const uint8_t * _Nonnull data, size_t length, const char * _Nonnull input,
                    char * _Nonnull output, int capacity);

#ifdef __cplusplus
}
#endif
