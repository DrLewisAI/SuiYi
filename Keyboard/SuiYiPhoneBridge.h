#ifndef SUIYI_PHONE_BRIDGE_H
#define SUIYI_PHONE_BRIDGE_H
#include "../RimeKit/SuiYiRime.h"
#import <UIKit/UIKit.h>

// During input-view teardown UIKit can return nil for the normally non-null
// documentIdentifier. Check it before Swift tries to unconditionally bridge UUID.
static inline NSUUID * _Nullable SYPhoneDocumentID(id _Nullable object) {
    if (![object respondsToSelector:@selector(documentIdentifier)]) return nil;
    id result = [(id<UITextDocumentProxy>)object documentIdentifier];
    return [result isKindOfClass:NSUUID.class] ? (NSUUID *)result : nil;
}
#endif
