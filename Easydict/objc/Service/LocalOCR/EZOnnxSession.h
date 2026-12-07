//
//  Copyright © 2026 izual. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Local model tensor element types (values match ONNXTensorElementDataType).
typedef NS_ENUM(NSInteger, EZOnnxElementType) {
    EZOnnxElementTypeFloat = 1,
    EZOnnxElementTypeUInt8 = 2,
    EZOnnxElementTypeInt32 = 6,
    EZOnnxElementTypeInt64 = 7,
    EZOnnxElementTypeFloat16 = 10,
};

/// One output tensor copied out of ONNX Runtime.
@interface EZOnnxTensor : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSData *data;
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *shape;
@property (nonatomic, assign, readonly) EZOnnxElementType elementType;

@end

/// An inference session on top of ONNX Runtime's C API. The runtime library
/// (libonnxruntime.dylib, bundled in Contents/Frameworks) is loaded on first use, so the app still
/// launches where it cannot be loaded (it requires macOS 14).
@interface EZOnnxSession : NSObject

/// Checks the operating system and library path without loading the runtime.
+ (BOOL)isRuntimeAvailable;

/// Loads the runtime if needed; returns NO with an error when it is missing or unsupported.
+ (BOOL)loadRuntime:(NSError **)error;

- (nullable instancetype)initWithModelPath:(NSString *)modelPath error:(NSError **)error;

/// Tries Core ML with a compiled-model cache, then falls back to CPU.
- (nullable instancetype)initWithModelPath:(NSString *)modelPath
                         coreMLCachePath:(nullable NSString *)coreMLCachePath
                                    error:(NSError **)error;

@property (nonatomic, copy, readonly) NSArray<NSString *> *inputNames;
@property (nonatomic, copy, readonly) NSArray<NSString *> *outputNames;

/// Runs the model with a single input tensor and returns every output, in the model's output order.
- (nullable NSArray<EZOnnxTensor *> *)runWithInputName:(NSString *)inputName
                                                  data:(NSData *)data
                                           elementType:(EZOnnxElementType)elementType
                                                 shape:(NSArray<NSNumber *> *)shape
                                                 error:(NSError **)error;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
