#import "FFmpegBridge.h"
#import <ffmpegkit/FFmpegKit.h>
#import <ffmpegkit/FFprobeKit.h>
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
+ (int64_t)probeArguments:(NSArray<NSString *> *)arguments completion:(void (^)(int, NSData * _Nullable))completion {
    MediaInformationSession *session = [FFprobeKit getMediaInformationFromCommandArgumentsAsync:arguments
        withCompleteCallback:^(MediaInformationSession *finished) {
            ReturnCode *code = [finished getReturnCode];
            NSDictionary *properties = [[finished getMediaInformation] getAllProperties];
            NSData *data = properties ? [NSJSONSerialization dataWithJSONObject:properties options:0 error:nil] : nil;
            completion(code ? [code getValue] : -1, data);
        } withLogCallback:^(Log *entry) {} onDispatchQueue:dispatch_get_global_queue(QOS_CLASS_UTILITY, 0) withTimeout:5000];
    return [session getSessionId];
}
+ (int64_t)scanArguments:(NSArray<NSString *> *)arguments completion:(void (^)(int))completion {
    FFprobeSession *session = [FFprobeKit executeWithArgumentsAsync:arguments withCompleteCallback:^(FFprobeSession *finished) {
        ReturnCode *code = [finished getReturnCode];
        completion(code ? [code getValue] : -1);
    }];
    return [session getSessionId];
}
+ (void)cancelSession:(int64_t)sessionID { [FFmpegKit cancel:(long)sessionID]; }
@end
