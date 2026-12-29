#import "Careful.h"

NSString *CarefulTry(NS_NOESCAPE void (^work)(void)) {
    @try {
        work();
        return nil;
    } @catch (NSException *e) {
        return e.reason ?: e.name;
    }
}
