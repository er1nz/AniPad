#import <Foundation/Foundation.h>
#include <stdio.h>
int main(int argc,char **argv){@autoreleasepool {
 if (argc != 3) return 1;
 NSString *base=[@(argv[2]) stringByAppendingPathComponent:@"Info.plist"];
 NSDictionary *reynard=[NSDictionary dictionaryWithContentsOfFile:base];
 if (![reynard[@"CFBundleShortVersionString"] isEqual:@"0.25.1"]) {
    fprintf(stderr, "Expected Reynard 0.25.1 at %s\n", argv[2]);
    return 2;
 }
 NSString *root=@(argv[1]), *identifier=@"com.er1nz.Anipad";
 NSString *helper=[root stringByAppendingPathComponent:@"PlugIns/Reynard Helper.appex/Info.plist"];
 NSMutableDictionary *ext=[NSMutableDictionary dictionaryWithContentsOfFile:helper];
 if(![ext[@"CFBundleIdentifier"] isEqual:@"com.minh-ton.Reynard.Helper"])return 2;
 ext[@"CFBundleIdentifier"]=[identifier stringByAppendingString:@".Helper"];
 ext[@"CFBundleVersion"]=@"10200";ext[@"CFBundleShortVersionString"]=@"1.2.0";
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
 NSString *sharePath=[root stringByAppendingPathComponent:@"PlugIns/AniPadShare.appex/Info.plist"];
 NSMutableDictionary *share=[NSMutableDictionary dictionaryWithContentsOfFile:sharePath];
 if(![share[@"CFBundleIdentifier"] isEqual:@"com.er1nz.Anipad.Share"])return 5;
 share[@"CFBundleVersion"]=ext[@"CFBundleVersion"];
 share[@"CFBundleShortVersionString"]=ext[@"CFBundleShortVersionString"];
 if(![share writeToFile:sharePath atomically:YES])return 5;
 [info removeObjectForKey:@"UIUserInterfaceStyle"];
 return [info writeToFile:[root stringByAppendingPathComponent:@"Info.plist"] atomically:YES]?0:4;
}}
