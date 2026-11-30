#import "HostSession.h"
#import <os/log.h>
#include <signal.h>

@interface HostProcess : NSObject
@property NSTask *task;
@property NSFileHandle *input, *output;
@property NSDate *used;
// requests waiting for the host (e.g. the PIN dialog), such a host is never stopped as idle
@property NSInteger pending;
@end
@implementation HostProcess
@end

static NSMutableDictionary<NSString *, HostProcess *> *sessions;
static os_log_t logger;

@implementation HostSession

+ (void)initialize {
    sessions = [NSMutableDictionary new];
    logger = os_log_create(MIT_LOG_SUBSYSTEM, "host");
    signal(SIGPIPE, SIG_IGN);
}

// The host is installed next to the bridge
static NSString *hostPath(void) {
    NSString *dir = NSProcessInfo.processInfo.arguments[0].stringByResolvingSymlinksInPath.stringByDeletingLastPathComponent;
    return [dir stringByAppendingPathComponent:@"chrome-token-signing.app/Contents/MacOS/chrome-token-signing"];
}

static HostProcess *start(NSString **error) {
    HostProcess *p = [HostProcess new];
    p.task = [NSTask new];
    p.task.executableURL = [NSURL fileURLWithPath:hostPath()];
    NSPipe *in = [NSPipe pipe], *out = [NSPipe pipe];
    p.task.standardInput = in;
    p.task.standardOutput = out;
    p.input = in.fileHandleForWriting;
    p.output = out.fileHandleForReading;
    NSError *e;
    if (![p.task launchAndReturnError:&e]) {
        os_log_error(logger, "Host start failed: %{public}@", e);
        *error = [NSString stringWithFormat:@"host_start: %@", e.localizedDescription];
        return nil;
    }
    os_log(logger, "Host started, pid %d", p.task.processIdentifier);
    return p;
}

+ (NSUInteger)stopIdle:(NSTimeInterval)limit {
    @synchronized (sessions) {
        for (NSString *sid in sessions.allKeys) {
            HostProcess *p = sessions[sid];
            if (!p.task.running || (p.pending == 0 && -[p.used timeIntervalSinceNow] > limit)) {
                os_log(logger, "Session %{public}@ ended", sid);
                [p.task terminate];
                [sessions removeObjectForKey:sid];
            }
        }
        return sessions.count;
    }
}

+ (NSData *)send:(NSData *)json session:(NSString *)session error:(NSString **)error {
    HostProcess *p;
    @synchronized (sessions) {
        p = session.length ? sessions[session] : nil;
        if (!p || !p.task.running) {
            p = start(error);
            if (!p) {
                return nil;
            }
            if (session.length) {
                sessions[session] = p;
            }
        }
        p.used = [NSDate date];
        p.pending++;
    }
    @synchronized (p) {
        uint32_t size = (uint32_t)json.length;
        NSMutableData *frame = [NSMutableData dataWithBytes:&size length:sizeof(size)];
        [frame appendData:json];
        NSError *e;
        NSData *body = nil;
        if ([p.input writeData:frame error:&e]) {
            NSData *head = [p.output readDataUpToLength:sizeof(size) error:&e];
            if (head.length == sizeof(size)) {
                memcpy(&size, head.bytes, sizeof(size));
                body = [p.output readDataUpToLength:size error:&e];
            }
        }
        @synchronized (sessions) {
            p.used = [NSDate date];
            p.pending--;
        }
        BOOL ok = body && body.length == size;
        if (!session.length || !ok) {
            [p.task terminate];
            if (session.length) {
                @synchronized (sessions) {
                    [sessions removeObjectForKey:session];
                }
            }
        }
        if (!ok) {
            os_log_error(logger, "Host exited without a reply: %{public}@", e);
            *error = @"host_exited";
            return nil;
        }
        return body;
    }
}

@end
