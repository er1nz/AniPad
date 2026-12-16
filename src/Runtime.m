#import "Runtime.h"
#import <stdbool.h>
#include <stdatomic.h>

// GeckoViewRuntimeSupport.h ABI in the 0.25.1 release.
typedef struct { int32_t major, minor, patch; } OSVersion;
typedef struct { uint8_t hasTXM; OSVersion version; } RuntimeInfo;
extern void ReportJITStatusForChild(int32_t pid, bool enabled, RuntimeInfo info);

// Same existing-state check used by Reynard 0.25.1. Never attach a
// debugger, alter signing flags or request additional privileges.
extern int csops(pid_t pid, unsigned int operation, void *result, size_t size);
static bool JITAvailable(pid_t pid, NSString *type, OSVersion version) {
    if (version.major != 15 || ![type isEqualToString:@"tab"]) return false;
    uint32_t flags = 0;
    const uint32_t debugged = 0x10000000;
    return csops(pid, 0, &flags, sizeof(flags)) == 0 && (flags & debugged) != 0;
}

static atomic_uint readyTabs, fallbackTabs;
NSString *AniPadJITStatus(void) {
    return [NSString stringWithFormat:@"Процессы вкладок с JIT — %u, без JIT — %u",
        atomic_load(&readyTabs), atomic_load(&fallbackTabs)];
}

void ConfigureRuntime(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    RuntimeInfo info = {0, {(int32_t)v.majorVersion, (int32_t)v.minorVersion, (int32_t)v.patchVersion}};
    [NSNotificationCenter.defaultCenter addObserverForName:@"GeckoRuntime.ChildProcessDidStart"
        object:nil queue:nil usingBlock:^(NSNotification *event) {
            int32_t pid = [event.userInfo[@"pid"] intValue];
            if (pid <= 0) return;
            NSString *type = event.userInfo[@"processType"];
            bool ready = JITAvailable(pid, type, info.version);
            ReportJITStatusForChild(pid, ready, info);
            if ([type isEqualToString:@"tab"]) {
                if (ready) atomic_fetch_add(&readyTabs, 1);
                else atomic_fetch_add(&fallbackTabs, 1);
            }
        }];
}
