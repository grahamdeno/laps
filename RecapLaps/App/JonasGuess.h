#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if TARGET_OS_IPHONE
NS_ASSUME_NONNULL_BEGIN

/// How a word that's on no list might sound, from espeak-ng (0.69; scripts/voice/get_guess.sh). Letters in, sounds out; it reaches nothing. Not safe from two threads at once.
@interface JonasGuess : NSObject
/// `data`: the folder that holds espeak-ng-data. Nil when it can't start.
- (nullable instancetype)initWithData:(NSString *)data;
- (nullable NSString *)soundsOf:(NSString *)word;
@end

NS_ASSUME_NONNULL_END
#endif
