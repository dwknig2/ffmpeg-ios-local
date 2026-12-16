#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface LCFFmpeg : NSObject
+ (NSString *)version;
+ (int64_t)runArguments:(NSArray<NSString *> *)arguments
                   log:(void (^)(NSString *))log
              progress:(void (^)(double))progress
            completion:(void (^)(int, NSString *))completion;
+ (int64_t)probeArguments:(NSArray<NSString *> *)arguments
               completion:(void (^)(int, NSData * _Nullable))completion;
+ (int64_t)scanArguments:(NSArray<NSString *> *)arguments completion:(void (^)(int))completion;
+ (void)cancelSession:(int64_t)sessionID;
@end
NS_ASSUME_NONNULL_END
