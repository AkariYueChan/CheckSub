#import "SVGRenderer.h"
#import <CoreText/CoreText.h>
#include "lunasvg.h"
#include <algorithm>
#include <cmath>
#include <mutex>

@implementation SVGRenderer
+ (CGImageRef)render:(NSData *)data pixels:(NSInteger)pixels {
    if (!data.length || pixels < 1 || pixels > 1024) return NULL;
    static std::mutex renderer;
    std::lock_guard<std::mutex> lock(renderer);
    static dispatch_once_t registered;
    dispatch_once(&registered, ^{
        for (NSString *family in @[@"Helvetica", @"Helvetica-Bold", @"PingFangSC-Regular"]) {
            CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)family, 12, NULL);
            NSURL *file = CFBridgingRelease(CTFontCopyAttribute(font, kCTFontURLAttribute));
            if (file.fileURL) {
                const char *alias = [family hasPrefix:@"PingFang"] ? "PingFang SC" : "sans-serif";
                lunasvg_add_font_face_from_file(alias, [family hasSuffix:@"Bold"], false, file.fileSystemRepresentation);
            }
            CFRelease(font);
        }
    });
    auto document = lunasvg::Document::loadFromData((const char *)data.bytes, data.length);
    if (!document) return NULL;
    double w = document->width(), h = document->height();
    if (!std::isfinite(w) || !std::isfinite(h) || w <= 0 || h <= 0) return NULL;
    double scale = pixels / std::max(w, h);
    auto bitmap = document->renderToBitmap(std::max(1, (int)std::round(w*scale)), std::max(1, (int)std::round(h*scale)));
    if (bitmap.isNull()) return NULL;
    // LunaSVG returns premultiplied ARGB32, little-endian on iPhone.
    NSData *copy = [NSData dataWithBytes:bitmap.data() length:bitmap.stride()*bitmap.height()];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)copy);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(bitmap.width(), bitmap.height(), 8, 32, bitmap.stride(), space,
                                     kCGBitmapByteOrder32Little | (uint32_t)kCGImageAlphaPremultipliedFirst,
                                     provider, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return image;
}
@end
