#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if TARGET_OS_IPHONE
NS_ASSUME_NONNULL_BEGIN

/// Runs Jonas's voice model on this device with ONNX Runtime (0.54.1). It reaches nothing.
@interface JonasEngine : NSObject
- (nullable instancetype)initWithModel:(NSString *)path threads:(int)threads error:(NSError **)error;
/// Sounds in (64-bit numbers and 32-bit floats); the voice and how long each sound lasts out, as 32-bit floats.
- (nullable NSArray<NSData *> *)speakTokens:(NSData *)tokens style:(NSData *)style extra:(NSData *)extra speed:(float)speed pitch:(float)pitch ceiling:(float)ceiling error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
#endif
