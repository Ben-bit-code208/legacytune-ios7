#import "LTURLLoadingCompat.h"

// See LTURLLoadingCompat.h: runtime lookup only, no direct class
// references, so no _OBJC_CLASS_$_NSMutableURLRequest /
// _OBJC_CLASS_$_NSURLSession bind opcodes are emitted.
NSMutableURLRequest *LTMutableURLRequestWithURL(NSURL *url) {
    Class cls = NSClassFromString(@"NSMutableURLRequest");
    return [(id)cls requestWithURL:url];
}

NSURLSession *LTSharedURLSession(void) {
    Class cls = NSClassFromString(@"NSURLSession");
    return [(id)cls sharedSession];
}
