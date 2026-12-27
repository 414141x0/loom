// CLoomKit/kit.m

#import "kit.h"
#if TARGET_OS_OSX

// From Carbon's CarbonEventsCore.h.
extern OSStatus EnableSecureEventInput(void);
extern OSStatus DisableSecureEventInput(void);

@implementation KitTextView
- (NSRange)existingRange:(NSRange)range { return NSMakeRange(range.location, 0); }
- (NSAttributedString *)textInRange:(NSRange)range { return [[NSAttributedString alloc] init]; }
- (NSRect)screenRectForRange:(NSRange)range { return NSZeroRect; }

- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual {
    NSRange r = [self existingRange:range];
    if (r.length == 0) return nil;
    if (actual) *actual = r;
    return [self textInRange:r];
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if (actual) *actual = range;
    return [self screenRectForRange:range];
}
@end

void kit_tell(id element, NSAccessibilityNotificationName what) { NSAccessibilityPostNotification(element, what); }
void kit_keep_keys_secret(bool isOn) { if (isOn) EnableSecureEventInput(); else DisableSecureEventInput(); }
#endif
