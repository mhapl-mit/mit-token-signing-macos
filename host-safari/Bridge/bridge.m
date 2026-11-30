/*
 * Bridge agent of the Safari extension: a launchd agent in the user's session, outside the
 * sandbox (/Library/LaunchAgents/cz.mit.consulting.tokensigning.bridge.plist). launchd starts it
 * when the app extension connects to its mach service; it runs the native host for each session
 * and quits after a while without sessions.
 *
 * Only our app extension signed by the Developer ID of M.I.T. Consulting may connect.
 * Built with -DMIT_ANY_CALLER (local builds signed ad hoc) any caller is accepted.
 */
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <os/log.h>
#import "HostSession.h"

static os_log_t logger;
static NSDate *lastUse;
// requests waiting for the host, the bridge does not quit meanwhile
static NSInteger inFlight;

#ifndef MIT_ANY_CALLER
static NSString *callerRequirement(void) {
    return [NSString stringWithFormat:@"anchor apple generic and identifier \"%@\" and "
            "certificate leaf[subject.OU] = \"%@\"", MIT_EXTENSION_ID, MIT_TEAM_ID];
}

// macOS 11 and 12: check the code signature of the calling process by its pid
static BOOL callerAllowed(NSXPCConnection *c) {
    SecCodeRef code = NULL;
    SecRequirementRef req = NULL;
    BOOL ok = SecCodeCopyGuestWithAttributes(NULL, (__bridge CFDictionaryRef)@{
                  (__bridge NSString *)kSecGuestAttributePid: @(c.processIdentifier)}, kSecCSDefaultFlags, &code) == errSecSuccess
        && SecRequirementCreateWithString((__bridge CFStringRef)callerRequirement(), kSecCSDefaultFlags, &req) == errSecSuccess
        && SecCodeCheckValidity(code, kSecCSDefaultFlags, req) == errSecSuccess;
    if (code) CFRelease(code);
    if (req) CFRelease(req);
    return ok;
}
#endif

@interface Bridge : NSObject <NSXPCListenerDelegate, MITBridge>
@end

@implementation Bridge

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)c {
#ifndef MIT_ANY_CALLER
    if (@available(macOS 13.0, *)) {
        // checked by XPC for every message, by the audit token
        [c setCodeSigningRequirement:callerRequirement()];
    } else if (!callerAllowed(c)) {
        os_log_error(logger, "Connection from pid %d refused: not our signed extension", c.processIdentifier);
        return NO;
    }
#endif
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(MITBridge)];
    c.exportedObject = self;
    [c resume];
    return YES;
}

- (void)send:(NSData *)json session:(NSString *)session reply:(void (^)(NSData *, NSString *))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        inFlight++;
        lastUse = [NSDate date];
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSData *response = [HostSession send:json session:session error:&error];
        reply(response, error);
        dispatch_async(dispatch_get_main_queue(), ^{
            inFlight--;
            lastUse = [NSDate date];
        });
    });
}

@end

int main(void) {
    @autoreleasepool {
        logger = os_log_create(MIT_LOG_SUBSYSTEM, "bridge");
        os_log(logger, "Bridge started");
        lastUse = [NSDate date];
        Bridge *bridge = [Bridge new];
        NSXPCListener *listener = [[NSXPCListener alloc] initWithMachServiceName:MIT_BRIDGE_SERVICE];
        listener.delegate = bridge;
        [listener resume];
        // A page closed without DONE leaves its host waiting: stop it after 15 minutes without
        // requests (a host waiting for the PIN is never stopped). Without sessions and requests
        // quit after 10 minutes, launchd starts the bridge again on demand.
        [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) {
            if ([HostSession stopIdle:15 * 60] == 0 && inFlight == 0 && -lastUse.timeIntervalSinceNow > 10 * 60) {
                os_log(logger, "Bridge idle, quitting");
                exit(0);
            }
        }];
        [NSRunLoop.mainRunLoop run];
    }
    return 0;
}
