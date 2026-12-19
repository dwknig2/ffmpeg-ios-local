#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface LCFFmpeg : NSObject
+ (NSString *)version;
- (instancetype)initWithArguments:(NSArray<NSString *> *)arguments probe:(BOOL)probe scan:(BOOL)scan;
@property (atomic, readonly) int64_t identifier;
@property (atomic, readonly, nullable) NSNumber *terminalCode;
@property (atomic, readonly, nullable) NSData *data;
@property (atomic, readonly) double seconds;
- (NSString *)drainLog;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
