#ifndef SUIYI_RIME_H
#define SUIYI_RIME_H
#include <stdint.h>
#include "PhoneSegments.h"
#ifdef __cplusplus
extern "C" {
#endif

// All calls are serialized by RimeInput on the main actor. Borrowed UTF-8
// strings last until the next edit on the same session.
typedef struct SYRimeSession SYRimeSession;
int SYRimeStart(const char *sharedPath, const char *userPath, int diagnostic);
const char *SYRimeVersion(void);
SYRimeSession *SYRimeOpen(void);
void SYRimeClose(SYRimeSession *session);
void SYRimeReset(SYRimeSession *session);
int SYRimeType(SYRimeSession *session, int ascii);
int SYRimeSet(SYRimeSession *session, const char *input);
int SYRimeBackspace(SYRimeSession *session);
int SYRimeChoose(SYRimeSession *session, int index);
void SYRimeRead(SYRimeSession *session, int limit);
const char *SYRimeRaw(SYRimeSession *session);
const char *SYRimePreedit(SYRimeSession *session);
const char *SYRimeCommit(SYRimeSession *session);
const char *SYRimePreview(SYRimeSession *session);
const char *SYRimeItem(SYRimeSession *session, int index);
int SYRimeCount(SYRimeSession *session);
int SYRimeHasMore(SYRimeSession *session);
#ifdef __cplusplus
}
#endif

#endif
