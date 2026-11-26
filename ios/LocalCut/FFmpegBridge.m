#import "FFmpegBridge.h"
#import <ffmpegkit/FFmpegKit.h>
#import <ffmpegkit/FFmpegKitConfig.h>
#import <ffmpegkit/ReturnCode.h>
#import <ffmpegkit/Statistics.h>
@implementation LCFFmpeg
+ (NSString *)version { return [FFmpegKitConfig getFFmpegVersion] ?: @"unknown"; }
+ (int64_t)runArguments:(NSArray<NSString *> *)arguments log:(void (^)(NSString *))log progress:(void (^)(double))progress completion:(void (^)(int, NSString *))completion {
    FFmpegSession *session = [FFmpegKit executeWithArgumentsAsync:arguments withCompleteCallback:^(FFmpegSession *finished) {
        ReturnCode *code = [finished getReturnCode];
        completion(code ? [code getValue] : -1, [finished getAllLogsAsString] ?: @"");
    } withLogCallback:^(Log *entry) { log([entry getMessage] ?: @""); }
    withStatisticsCallback:^(Statistics *statistics) { progress([statistics getTime] / 1000.0); }];
    return [session getSessionId];
}
+ (void)cancelSession:(int64_t)sessionID { [FFmpegKit cancel:(long)sessionID]; }
@end
