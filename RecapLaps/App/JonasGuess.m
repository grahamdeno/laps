#import "JonasGuess.h"

#if TARGET_OS_IPHONE
#import <espeak-ng/speak_lib.h>

@implementation JonasGuess

- (instancetype)initWithData:(NSString *)data {
    if (!(self = [super init])) { return nil; }
    // 0x8000: never closes the app when its data is missing. No sound is made.
    if (espeak_Initialize(AUDIO_OUTPUT_SYNCHRONOUS, 0, data.fileSystemRepresentation, espeakINITIALIZE_DONT_EXIT) < 0) { return nil; }
    if (espeak_SetVoiceByName("en") != EE_OK) { return nil; }
    return self;
}

- (NSString *)soundsOf:(NSString *)word {
    const char *text = word.UTF8String;
    const void *left = text;
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    // Its own alphabet for sounds, with ^ between two that belong together, as the kit asks for it.
    const int mode = espeakPHONEMES_IPA | espeakPHONEMES_TIE | ('^' << 8);
    while (left) {
        const char *s = espeak_TextToPhonemes(&left, espeakCHARS_UTF8, mode);
        NSString *part = s ? [NSString stringWithUTF8String:s] : nil;
        if (part) { [out addObject:part]; }
    }
    return [out componentsJoinedByString:@" "];
}

@end
#endif
