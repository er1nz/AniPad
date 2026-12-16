#import "Runtime.h"
#import <stdbool.h>
#include <stdatomic.h>

// GeckoViewRuntimeSupport.h ABI in the 0.25.1 release.
typedef struct { int32_t major, minor, patch; } OSVersion;
typedef struct { uint8_t hasTXM; OSVersion version; } RuntimeInfo;
extern void ReportJITStatusForChild(int32_t pid, bool enabled, RuntimeInfo info);

#import "TabStatus.h"

static atomic_uint readyTabs, fallbackTabs;
NSString *AniPadJITStatus(void) {
    return [NSString stringWithFormat:@"Запуски вкладок с флагом CS_DEBUGGED — %u, без подтверждения — %u",
        atomic_load(&readyTabs), atomic_load(&fallbackTabs)];
}

void ConfigureRuntime(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    NSURL *dir = v.majorVersion == 15 ? StatusDirectory() : nil;
    NSData *token = StartStatusSession(dir);
    RuntimeInfo info = {0, {(int32_t)v.majorVersion, (int32_t)v.minorVersion, (int32_t)v.patchVersion}};
    [NSNotificationCenter.defaultCenter addObserverForName:@"GeckoRuntime.ChildProcessDidStart"
        object:nil queue:nil usingBlock:^(NSNotification *event) {
            int32_t pid = [event.userInfo[@"pid"] intValue];
            if (pid <= 0) return;
            NSString *type = event.userInfo[@"processType"];
            BOOL confirmed = ConsumeStatus(dir, token, pid);
            bool ready = info.version.major == 15 && [type isEqualToString:@"tab"] &&
                (confirmed || HasDebugFlag(pid));
            ReportJITStatusForChild(pid, ready, info);
            if ([type isEqualToString:@"tab"]) {
                if (ready) atomic_fetch_add(&readyTabs, 1);
                else atomic_fetch_add(&fallbackTabs, 1);
            }
        }];
}
