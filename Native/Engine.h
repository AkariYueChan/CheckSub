#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface LedgerEngine : NSObject
+ (nullable NSData *)call:(NSString *)operation arguments:(NSArray<NSString *> *)arguments error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END

#import "SVGRenderer.h"
