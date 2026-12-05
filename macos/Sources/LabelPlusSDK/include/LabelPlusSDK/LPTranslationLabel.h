#import <Foundation/Foundation.h>
#import <LabelPlusSDK/LPError.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_SENDABLE
@interface LPTranslationLabel : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@property (nonatomic, readonly) double x;
@property (nonatomic, readonly) double y;
@property (nonatomic, readonly) uint32_t categoryIndex;
@property (nonatomic, copy, readonly) NSString *text;

- (BOOL)setPositionWithX:(double)x
                       y:(double)y
                   error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(setPosition(x:y:));

- (BOOL)setCategoryIndex:(uint32_t)categoryIndex
                   error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(setCategoryIndex(_:));

- (BOOL)setText:(NSString *)text
          error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(setText(_:));

@end

NS_ASSUME_NONNULL_END
