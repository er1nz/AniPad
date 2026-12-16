#import "TabStatus.h"

// Complete the self-check before Gecko signals child startup to the host.
__attribute__((constructor)) static void PublishTabStatus(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 15 ||
            !HasDebugFlag(getpid())) return;
        NSURL *dir = StatusDirectory();
        if (!dir) return;
        NSData *token = [NSData dataWithContentsOfURL:[dir URLByAppendingPathComponent:@"launch"]];
        if (token.length == 36) [token writeToURL:StatusMessage(dir,getpid()) atomically:YES];
    }
}
