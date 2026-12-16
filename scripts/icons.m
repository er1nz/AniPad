#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <zlib.h>
#include <arpa/inet.h>

typedef struct {float rgb[3];} Pixel;
static double sinc(double x) { return fabs(x)<1e-10 ? 1 : sin(M_PI*x)/(M_PI*x); }

// Resample in linear light with a scale-adjusted Lanczos-3 kernel.
// Transpose during each pass, so the two passes restore the original axes.
static Pixel *pass(const Pixel *src,int width,int height,int out) {
    Pixel *dst=calloc((size_t)out*height,sizeof(Pixel));
    double step=(double)width/out;
    double *weights=malloc(width*sizeof(double));
    for(int x=0;x<out;x++){
        double center=(x+.5)*step-.5, sum=0;
        int lo=MAX(0,(int)ceil(center-3*step));
        int hi=MIN(width-1,(int)floor(center+3*step));
        for(int i=lo;i<=hi;i++) {
            double d=(i-center)/step;
            sum+=(weights[i]=sinc(d)*sinc(d/3));
        }
        for(int y=0;y<height;y++) {
            double c[3]={0};
            for(int i=lo;i<=hi;i++)
                for(int k=0;k<3;k++) c[k]+=src[y*width+i].rgb[k]*weights[i];
            for(int k=0;k<3;k++) dst[x*height+y].rgb[k]=c[k]/sum;
        }
    }
    free(weights);
    return dst;
}
static void word(NSMutableData *d,uint32_t n) {
    n=htonl(n); [d appendBytes:&n length:4];
}
static void chunk(NSMutableData *d,const char *type,const void *bytes,unsigned n) {
    word(d,n); [d appendBytes:type length:4];
    unsigned crc=crc32(0,(const Bytef*)type,4);
    if(n){[d appendBytes:bytes length:n];crc=crc32(crc,bytes,n);}
    word(d,crc);
}
static NSData *png(const Pixel *src,int w,int size){
    Pixel *rows=pass(src,w,w,size);
    Pixel *pixels=pass(rows,w,size,size);
    free(rows);
    unsigned len=size*(size*3+1);
    Bytef *scan=malloc(len),*p=scan;
    for(int y=0;y<size;y++){
        *p++=1;
        int prev[3]={0};
        for(int x=0;x<size;x++)for(int k=0;k<3;k++){
            double v=fmin(1,fmax(0,pixels[y*size+x].rgb[k]));
            int b=lround(255*(v<=.0031308 ? 12.92*v : 1.055*pow(v,1/2.4)-.055));
            *p++=(Bytef)(b-prev[k]);prev[k]=b;
        }
    }
    free(pixels);
    uLongf n=compressBound(len);
    Bytef *out=malloc(n);
    if(compress2(out,&n,scan,len,9)!=Z_OK)exit(4);
    free(scan);
    NSMutableData *data=[NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n" length:8];
    Bytef h[]={0,0,size>>8,size&255,0,0,size>>8,size&255,8,2,0,0,0}, intent=0;
    chunk(data,"IHDR",h,sizeof h);chunk(data,"sRGB",&intent,1);
    chunk(data,"IDAT",out,n);chunk(data,"IEND",NULL,0);free(out);
    return data;
}
int main(){@autoreleasepool {
    CGImageSourceRef input=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@"assets/Source.png"],NULL);
    if(!input)return 1;
    CGImageRef image=CGImageSourceCreateImageAtIndex(input,0,NULL);
    int w=(int)CGImageGetWidth(image);
    if(w!=CGImageGetHeight(image)||w<1024)return 2;
    uint8_t *rgba=calloc(w*w,4);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(rgba,w,w,8,w*4,space,kCGImageAlphaNoneSkipLast|kCGBitmapByteOrder32Big);
    if(!ctx)return 3;
    CGContextDrawImage(ctx,CGRectMake(0,0,w,w),image);
    CGContextRelease(ctx);CGColorSpaceRelease(space);CGImageRelease(image);CFRelease(input);
    Pixel *src=malloc(w*w*sizeof(Pixel));
    for(int i=0;i<w*w;i++)for(int k=0;k<3;k++){
        double c=rgba[4*i+k]/255.;
        src[i].rgb[k]=c<=.04045?c/12.92:pow((c+.055)/1.055,2.4);
    }
    free(rgba);
    NSString *dir=@"assets/AppIcon.appiconset";
    NSMutableDictionary *cache=[NSMutableDictionary dictionary];
    NSMutableArray *images=[NSMutableArray array];
    NSDictionary *sets=@{@"iphone":@[@"20:23",@"29:123",@"40:23",@"57:12",@"60:23"],
                         @"ipad":@[@"20:12",@"29:12",@"40:12",@"50:12",@"72:12",@"76:12",@"83.5:2"],
                         @"ios-marketing":@[@"1024:1"]};
    for(NSString *idiom in @[@"iphone",@"ipad",@"ios-marketing"])for(NSString *spec in sets[idiom]){
        NSArray *pair=[spec componentsSeparatedByString:@":"];
        NSString *size=[NSString stringWithFormat:@"%@x%@",pair[0],pair[0]], *scales=pair[1];
        for(int j=0;j<scales.length;j++){
            int scale=[scales characterAtIndex:j]-'0',n=lround([pair[0] doubleValue]*scale);
            NSString *suffix=scale==1?@"":[NSString stringWithFormat:@"@%dx",scale];
            NSString *name=[NSString stringWithFormat:@"AppIcon%@%@%@.png",size,suffix,[idiom isEqual:@"ipad"]?@"~ipad":@""];
            if(!cache[@(n)])cache[@(n)]=png(src,w,n);
            if(![cache[@(n)] writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES])return 5;
            CGImageSourceRef verify=CGImageSourceCreateWithData((__bridge CFDataRef)cache[@(n)],NULL);
            CGImageRef decoded=CGImageSourceCreateImageAtIndex(verify,0,NULL);
            if(!decoded||CGImageGetWidth(decoded)!=n||CGImageGetHeight(decoded)!=n||((const Bytef *)[cache[@(n)] bytes])[25]!=2)return 6;
            CGImageRelease(decoded);CFRelease(verify);
            [images addObject:@{@"size":size,@"idiom":idiom,@"scale":[NSString stringWithFormat:@"%dx",scale],@"filename":name}];
        }
    }
    free(src);
    NSDictionary *catalog=@{@"images":images,@"info":@{@"version":@1,@"author":@"xcode"}};
    NSData *manifest=[NSJSONSerialization dataWithJSONObject:catalog options:NSJSONWritingPrettyPrinted error:nil];
    if(![manifest writeToFile:[dir stringByAppendingPathComponent:@"Contents.json"] atomically:YES])return 7;
    printf("%dpx source, %lu slots, %lu unique sizes verified\n",w,(unsigned long)images.count,(unsigned long)cache.count);
}}
