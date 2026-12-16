#import <Foundation/Foundation.h>
int main(int argc,char **argv){@autoreleasepool {
 NSString *root=@(argv[1]), *identifier=@"org.local.anipad.gecko";
 NSString *helper=[root stringByAppendingPathComponent:@"PlugIns/Reynard Helper.appex/Info.plist"];
 NSMutableDictionary *ext=[NSMutableDictionary dictionaryWithContentsOfFile:helper];
 if(![ext[@"CFBundleIdentifier"] isEqual:@"com.minh-ton.Reynard.Helper"])return 2;
 ext[@"CFBundleIdentifier"]=[identifier stringByAppendingString:@".Helper"];
 ext[@"CFBundleVersion"]=@"259";ext[@"CFBundleShortVersionString"]=@"0.25.9";
 if(![ext writeToFile:helper atomically:YES])return 3;
 NSMutableDictionary *info=[NSMutableDictionary dictionaryWithContentsOfFile:@"assets/Info.plist"];
 if (!info) return 4;
 info[@"CFBundleIdentifier"]=identifier;
 info[@"CFBundleName"]=@"AniPad";
 info[@"CFBundleDisplayName"]=@"AniPad";
 NSArray *phone=@[@"AppIcon60x60",@"AppIcon40x40",@"AppIcon29x29",@"AppIcon20x20",@"AppIcon57x57"];
 NSArray *pad=@[@"AppIcon76x76",@"AppIcon83.5x83.5",@"AppIcon40x40",@"AppIcon29x29",@"AppIcon20x20",@"AppIcon72x72",@"AppIcon50x50"];
 info[@"CFBundleIcons"]=@{@"CFBundlePrimaryIcon":@{@"CFBundleIconFiles":phone}};
 info[@"CFBundleIcons~ipad"]=@{@"CFBundlePrimaryIcon":@{@"CFBundleIconFiles":pad}};
 info[@"CFBundleVersion"]=ext[@"CFBundleVersion"];
 info[@"CFBundleShortVersionString"]=ext[@"CFBundleShortVersionString"];
 [info removeObjectForKey:@"UIUserInterfaceStyle"];
 info[@"UIApplicationSceneManifest"]=@{@"UIApplicationSupportsMultipleScenes":@NO,@"UISceneConfigurations":@{@"UIWindowSceneSessionRoleApplication":@[@{@"UISceneConfigurationName":@"Default Configuration",@"UISceneDelegateClassName":@"AniPad.SceneDelegate"}]}};
 return [info writeToFile:[root stringByAppendingPathComponent:@"Info.plist"] atomically:YES]?0:4;
}}
