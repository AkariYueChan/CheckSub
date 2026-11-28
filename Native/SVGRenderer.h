#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN
@interface SVGRenderer : NSObject
+ (CGImageRef _Nullable)render:(NSData *)data pixels:(NSInteger)pixels CF_RETURNS_RETAINED;
@end
NS_ASSUME_NONNULL_END
