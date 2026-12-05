#import <Foundation/Foundation.h>
#import <LabelPlusSDK/LPError.h>

@class LPTranslationLabel;
@class LPProofreadLabel;

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_SENDABLE
@interface LPProofreadPage : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, readonly, getter=isProofreadMode) BOOL proofreadMode;
@property (nonatomic, readonly) uint32_t translationLabelCount;
@property (nonatomic, readonly) uint32_t proofreadLabelCount;

- (BOOL)setName:(NSString *)name
          error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(setName(_:));

- (nullable LPTranslationLabel *)translationLabelAtIndex:(uint32_t)index
                                                   error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(translationLabel(at:));

- (nullable LPTranslationLabel *)addTranslationLabelWithX:(double)x
                                                        y:(double)y
                                            categoryIndex:(uint32_t)categoryIndex
                                                     text:(NSString *)text
                                                    error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(addTranslationLabel(x:y:categoryIndex:text:));

- (nullable LPTranslationLabel *)insertTranslationLabelAtIndex:(uint32_t)index
                                                             x:(double)x
                                                             y:(double)y
                                                 categoryIndex:(uint32_t)categoryIndex
                                                          text:(NSString *)text
                                                         error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(insertTranslationLabel(at:x:y:categoryIndex:text:));

- (BOOL)removeTranslationLabelAtIndex:(uint32_t)index
                                error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(removeTranslationLabel(at:));

- (BOOL)moveTranslationLabelFromIndex:(uint32_t)fromIndex
                              toIndex:(uint32_t)toIndex
                                error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(moveTranslationLabel(from:to:));

- (BOOL)clearTranslationLabelsAndReturnError:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(clearTranslationLabels());

- (nullable LPProofreadLabel *)proofreadLabelAtIndex:(uint32_t)index
                                               error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(proofreadLabel(at:));

- (nullable LPProofreadLabel *)addProofreadLabelWithX:(double)x
                                                    y:(double)y
                                        categoryIndex:(uint32_t)categoryIndex
                                                 text:(NSString *)text
                                                error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(addProofreadLabel(x:y:categoryIndex:text:));

- (nullable LPProofreadLabel *)insertProofreadLabelAtIndex:(uint32_t)index
                                                         x:(double)x
                                                         y:(double)y
                                             categoryIndex:(uint32_t)categoryIndex
                                                      text:(NSString *)text
                                                     error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(insertProofreadLabel(at:x:y:categoryIndex:text:));

- (BOOL)removeProofreadLabelAtIndex:(uint32_t)index
                              error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(removeProofreadLabel(at:));

- (BOOL)restoreProofreadLabelAtIndex:(uint32_t)index
                               error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(restoreProofreadLabel(at:));

- (BOOL)moveProofreadLabelFromIndex:(uint32_t)fromIndex
                            toIndex:(uint32_t)toIndex
                              error:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(moveProofreadLabel(from:to:));

- (BOOL)clearProofreadLabelsAndReturnError:(NSError * _Nullable * _Nullable)error
    NS_SWIFT_NAME(clearProofreadLabels());

@end

NS_ASSUME_NONNULL_END
