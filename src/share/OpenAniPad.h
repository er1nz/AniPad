#import <UIKit/UIKit.h>

// Based on Reynard 0.25.1 OpenInViewController. Only open our fixed wake-up URL.
@protocol AniPadWorkspace
+ (id)defaultWorkspace;
- (BOOL)openSensitiveURL:(NSURL *)url withOptions:(NSDictionary *)options;
@end

static inline BOOL OpenAniPad(UIResponder *sender) {
    NSURL *url = [NSURL URLWithString:@"anipad://open"];
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    if ([cls respondsToSelector:@selector(defaultWorkspace)]) {
        id workspace = [cls defaultWorkspace];
        if ([workspace respondsToSelector:@selector(openSensitiveURL:withOptions:)] &&
            [workspace openSensitiveURL:url withOptions:nil]) return YES;
    }
    // Older iPadOS versions may expose the host application in the responder chain.
    for (UIResponder *r = sender; r; r = r.nextResponder) {
        SEL open = NSSelectorFromString(@"openURL:");
        if ([r isKindOfClass:UIApplication.class] && [r respondsToSelector:open]) {
            BOOL (*sendURL)(id, SEL, NSURL *) = (BOOL (*)(id, SEL, NSURL *))[r methodForSelector:open];
            return sendURL(r, open, url);
        }
    }
    return NO;
}
