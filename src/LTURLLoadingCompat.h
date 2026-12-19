#import <Foundation/Foundation.h>

// URL-loading classes must be looked up at runtime, never referenced
// directly as [NSMutableURLRequest ...] / [NSURLSession ...].
//
// Why: the armv7 slice builds against the iPhoneOS 9.3 SDK (theos/sdks
// has no 7.x SDK) with an iOS 7.0 deployment target. In the 9.3 SDK
// stubs, _OBJC_CLASS_$_NSMutableURLRequest and
// _OBJC_CLASS_$_NSURLSession are attributed to CFNetwork (Foundation
// re-exports it), so ld64 emits two-level-namespace bind opcodes with
// "Expected in: CFNetwork". On iOS 7 those classes live in Foundation,
// not CFNetwork, so dyld kills the app at launch:
//   dyld: Symbol not found: _OBJC_CLASS_$_NSMutableURLRequest
//     Expected in: /System/Library/Frameworks/CFNetwork.framework/CFNetwork
// (verified on iPhone 4 / iOS 7; bind-opcode audit of the armv7 IPA
// showed exactly these two CFNetwork-bound symbols, everything else
// resolves to libobjc/Foundation/CoreFoundation/UIKit/AVFoundation/
// Security/libSystem as expected on iOS 7.)
//
// NSClassFromString emits no _OBJC_CLASS_$_ symbol at all; the runtime
// finds the class in whichever loaded image registers it (Foundation
// on iOS 7, CFNetwork-backed on newer systems). Do not "fix" this by
// linking CFNetwork explicitly or by reordering frameworks: the bind
// ordinal comes from the SDK stub attribution, not the link order.
NSMutableURLRequest *LTMutableURLRequestWithURL(NSURL *url);
NSURLSession *LTSharedURLSession(void);
