/*
 * MIT Token Signing for Safari
 *
 * The bridge runs the installed native host (the same one Chrome and Edge use) and talks to it
 * with the native messaging framing: 4 bytes length + JSON. One host process per session keeps
 * the certificate chosen by CERT for the following SIGN, like one Chrome port does.
 */
#import <Foundation/Foundation.h>

#define MIT_BRIDGE_SERVICE @"cz.mit.consulting.tokensigning.bridge"
#define MIT_EXTENSION_ID @"cz.mit.consulting.tokensigning.safari.extension"
#define MIT_TEAM_ID @"6XLXADSD3Q"
#define MIT_LOG_SUBSYSTEM "cz.mit.consulting.safari"

@protocol MITBridge
// session "" = one message, the host is stopped after the reply
- (void)send:(NSData *)json session:(NSString *)session reply:(void (^)(NSData *response, NSString *error))reply;
@end

@interface HostSession : NSObject
// Blocks until the host answers (the PIN dialog may take minutes)
+ (NSData *)send:(NSData *)json session:(NSString *)session error:(NSString **)error;
// Stops hosts idle longer than the limit, returns the number of sessions left
+ (NSUInteger)stopIdle:(NSTimeInterval)limit;
@end
