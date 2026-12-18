// GeckoViewSwiftSupport.h, Reynard 0.25.1. Keep the Objective-C ABI of WebRequest and fetch.
#import <Foundation/Foundation.h>
typedef NS_OPTIONS(NSUInteger, GeckoFetchFlags) {
    GeckoFetchFlagsNone = 0,
    GeckoFetchFlagsAnonymous = 1 << 0,
    GeckoFetchFlagsNoRedirects = 1 << 1,
    GeckoFetchFlagsPrivate = 1 << 3,
    GeckoFetchFlagsStreamFailureTest = 1 << 10,
    GeckoFetchFlagsOhttp = 1 << 11
};
typedef NS_ENUM(NSInteger, GeckoCacheMode) {
    GeckoCacheModeDefault = 1,
    GeckoCacheModeNoStore = 2,
    GeckoCacheModeReload = 3,
    GeckoCacheModeNoCache = 4,
    GeckoCacheModeForceCache = 5,
    GeckoCacheModeOnlyIfCached = 6
};
