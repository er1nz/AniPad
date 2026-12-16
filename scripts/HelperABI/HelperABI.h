#import <Foundation/Foundation.h>
#import "xpc/xpc.h"
@protocol GeckoProcessExtension <NSObject>
- (void)lockdownSandbox:(NSString * _Nonnull)revision;
@end
xpc_connection_t _Nullable XPCConnectionFromNSXPC(NSXPCConnection * _Nonnull connection);
