// CLoomKit/kit.h
// The few calls of AppKit that take pointers, and one of Carbon that nothing has replaced. Here they are checked, so that Swift has none.

#pragma once

#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A view that input methods write into. They ask for a range and give a place for the one they get, which is filled in here.
@interface KitTextView : NSView
/// The part of a range that there is. Its length is 0 if there is none.
- (NSRange)existingRange:(NSRange)range NS_SWIFT_NAME(existing(_:));
/// The text in a range that exists.
- (NSAttributedString *)textInRange:(NSRange)range NS_SWIFT_NAME(text(in:));
/// Where a range is on the screen.
- (NSRect)screenRectForRange:(NSRange)range NS_SWIFT_NAME(screenRect(for:));
- (nullable NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(nullable NSRangePointer)actual;
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(nullable NSRangePointer)actual;
@end

/// Tells VoiceOver that something about an element has changed.
void kit_tell(id element, NSAccessibilityNotificationName what);
/// Keeps what is typed from all other programs, as long as it is on.
void kit_keep_keys_secret(bool isOn);

NS_ASSUME_NONNULL_END
#endif
