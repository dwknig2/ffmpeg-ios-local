#import "FFmpegBridge.h"
#import <ffmpegkit/FFmpegKit.h>
#import <ffmpegkit/FFprobeKit.h>
#import <ffmpegkit/FFmpegKitConfig.h>
#import <ffmpegkit/ReturnCode.h>
#import <ffmpegkit/Statistics.h>

@interface LCFFmpeg ()
- (void)appendLog:(NSString *)text;
@property (atomic, readwrite) int64_t identifier;
@property (atomic, readwrite, strong) NSNumber *terminalCode;
@property (atomic, readwrite, strong) NSData *data;
@property (atomic, readwrite) double seconds;
@property (atomic) BOOL cancelled;
@property (nonatomic, strong) NSMutableString *pending;
@end

@implementation LCFFmpeg
+ (NSString *)version { return [FFmpegKitConfig getFFmpegVersion] ?: @"unknown"; }

// One owned worker. Completion is the synchronous native return, independent of
// log delivery or a notification. Never wait for the log queue to drain.
- (instancetype)initWithArguments:(NSArray<NSString *> *)arguments probe:(BOOL)probe scan:(BOOL)scan {
    if (!(self = [super init])) return nil;
    _pending = [NSMutableString string];
    __weak LCFFmpeg *weakWorker = self;
    id<Session> session;
    if (probe) session = [MediaInformationSession create:arguments];
    else if (scan) session = [FFprobeSession create:arguments];
    else session = [FFmpegSession create:arguments withCompleteCallback:^(FFmpegSession *unused) {}
        withLogCallback:^(Log *entry) { [weakWorker appendLog:[entry getMessage]]; }
        withStatisticsCallback:^(Statistics *stats) { weakWorker.seconds = [stats getTime] / 1000.0; }];
    _identifier = [session getSessionId];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            int result = -1;
            @try {
                if (!self.cancelled) {
                    if (probe) {
                        MediaInformationSession *info = (MediaInformationSession *)session;
                        [FFmpegKitConfig getMediaInformationExecute:info withTimeout:5000];
                        NSDictionary *properties = [[info getMediaInformation] getAllProperties];
                        if (properties) self.data = [NSJSONSerialization dataWithJSONObject:properties options:0 error:nil];
                    } else if (scan) [FFmpegKitConfig ffprobeExecute:(FFprobeSession *)session];
                    else [FFmpegKitConfig ffmpegExecute:(FFmpegSession *)session];
                    ReturnCode *code = [session getReturnCode];
                    if (code) result = [code getValue];
                }
            } @catch (NSException *exception) {
                [self appendLog:exception.reason];
            } @finally {
                self.terminalCode = @(result);
            }
        }
    });
    return self;
}
- (void)appendLog:(NSString *)text {
    @synchronized (self) {
        if (!text.length) return;
        [_pending appendString:text];
        if (_pending.length > 60000) [_pending deleteCharactersInRange:NSMakeRange(0, _pending.length - 60000)];
    }
}
- (NSString *)drainLog {
    @synchronized (self) {
        NSString *batch = [_pending copy];
        [_pending setString:@""];
        return batch;
    }
}
- (void)cancel {
    self.cancelled = YES;
    // A cancellation can arrive before registerSessionId resets its flag.
    // Reassert only for this worker, while it still owns the native slot.
    if (!self.terminalCode && self.identifier > 0) [FFmpegKit cancel:(long)self.identifier];
}
@end
