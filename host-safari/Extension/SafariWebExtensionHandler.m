/*
 * App extension that receives browser.runtime.sendNativeMessage() from the Safari extension.
 * It runs sandboxed, where the card drivers cannot read their configuration, so it only passes
 * the message over XPC to the bridge agent outside the sandbox (see docs/SAFARI.md).
 *
 * Message from the extension: {session, message} (one port) or a bare host message (one shot).
 */
#import <Foundation/Foundation.h>
#import <SafariServices/SafariServices.h>
#import <os/log.h>
#import "HostSession.h"

@interface SafariWebExtensionHandler : NSObject <NSExtensionRequestHandling>
@end

@implementation SafariWebExtensionHandler

static NSData *viaBridge(NSData *json, NSString *session, NSString **error) {
    NSXPCConnection *c = [[NSXPCConnection alloc] initWithMachServiceName:MIT_BRIDGE_SERVICE options:0];
    c.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(MITBridge)];
    [c resume];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSData *response = nil;
    __block NSString *err = nil;
    id<MITBridge> proxy = [c remoteObjectProxyWithErrorHandler:^(NSError *e) {
        err = [NSString stringWithFormat:@"bridge: %@", e.localizedDescription];
        dispatch_semaphore_signal(done);
    }];
    [proxy send:json session:session reply:^(NSData *r, NSString *e) {
        response = r;
        err = e;
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    [c invalidate];
    *error = err;
    return response;
}

- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    os_log_t log = os_log_create(MIT_LOG_SUBSYSTEM, "appex");
    NSExtensionItem *item = context.inputItems.firstObject;
    id input = item.userInfo[SFExtensionMessageKey];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDate *start = [NSDate date];
        NSDictionary *in = [input isKindOfClass:NSDictionary.class] ? input : @{};
        BOOL wrapped = [in[@"session"] isKindOfClass:NSString.class] && [in[@"message"] isKindOfClass:NSDictionary.class];
        NSDictionary *message = wrapped ? in[@"message"] : in;
        NSString *session = wrapped ? in[@"session"] : @"";
        NSData *json = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];

        NSString *error = nil;
        NSData *response = viaBridge(json, session, &error);
        id reply = response ? [NSJSONSerialization JSONObjectWithData:response options:0 error:nil] : nil;
        if (![reply isKindOfClass:NSDictionary.class]) {
            // background.js reports a missing program as no_implementation
            reply = @{@"result": @"technical_error"};
        }
        os_log(log, "%{public}@ %{public}@ after %.1f s: %{public}@ %{public}@", message[@"type"] ?: @"TEST",
               session, -start.timeIntervalSinceNow, reply[@"result"], error ?: @"");

        NSExtensionItem *out = [NSExtensionItem new];
        out.userInfo = @{SFExtensionMessageKey: wrapped ? @{@"message": reply, @"error": error ?: @""} : reply};
        [context completeRequestReturningItems:@[out] completionHandler:nil];
    });
}

@end
