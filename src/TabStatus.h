#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <unistd.h>

extern int csops(pid_t pid, unsigned int operation, void *result, size_t size);
static inline BOOL HasDebugFlag(pid_t pid) {
    uint32_t flags = 0;
    return csops(pid, 0, &flags, sizeof(flags)) == 0 && (flags & 0x10000000u) != 0;
}

// The app group belongs only to AniPad and its own extension. Each launch
// has a new identifier. No descriptor or lock survives a status exchange.
static inline NSURL *StatusDirectory(void) {
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:
        @"group.com.er1nz.Anipad.runtime"];
    return [root URLByAppendingPathComponent:@"Startup" isDirectory:YES];
}

static inline NSData *StartStatusSession(NSURL *dir) {
    if (!dir) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    for (NSURL *file in [fm contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil]) {
        if ([file.lastPathComponent hasPrefix:@"tab-"]) [fm removeItemAtURL:file error:nil];
    }
    NSData *token = [NSUUID.UUID.UUIDString dataUsingEncoding:NSUTF8StringEncoding];
    return [token writeToURL:[dir URLByAppendingPathComponent:@"launch"] atomically:YES] ? token : nil;
}

static inline NSURL *StatusMessage(NSURL *dir, pid_t pid) {
    return [dir URLByAppendingPathComponent:[NSString stringWithFormat:@"tab-%d",pid]];
}

static inline BOOL ConsumeStatus(NSURL *dir, NSData *token, pid_t pid) {
    if (!dir || !token || pid <= 0) return NO;
    NSURL *file = StatusMessage(dir,pid);
    NSData *value = [NSData dataWithContentsOfURL:file];
    if (!value || ![NSFileManager.defaultManager removeItemAtURL:file error:nil]) return NO;
    return [value isEqualToData:token];
}
