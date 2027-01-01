#import <Foundation/Foundation.h>
#import "AlfredEngine.h"
#import "JonasGuess.h"

/// Runs something that Apple's audio may refuse by raising an exception, which Swift can't catch and which would close the app (0.51).
/// Gives back the reason, or nil when it went well.
NSString *_Nullable CarefulTry(NS_NOESCAPE void (^_Nonnull work)(void));
