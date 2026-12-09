//
//  Copyright © 2026 izual. All rights reserved.
//

#import "EZOnnxSession.h"
#import <dlfcn.h>
#import "onnxruntime_c_api.h"

static NSString *const EZOnnxErrorDomain = @"com.ymtranslate.onnx";

static const OrtApi *gOrtApi = NULL;
static OrtEnv *gOrtEnv = NULL;

static NSString *EZOnnxRuntimePath(void) {
    // Bundled in Contents/Frameworks; YM_ONNXRUNTIME_PATH overrides it for command-line tests.
    return NSProcessInfo.processInfo.environment[@"YM_ONNXRUNTIME_PATH"]
        ?: [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libonnxruntime.dylib"];
}

static NSError *EZOnnxError(NSString *message) {
    return [NSError errorWithDomain:EZOnnxErrorDomain code:-1 userInfo:@{NSLocalizedDescriptionKey : message}];
}

/// Converts an OrtStatus into an NSError and releases it. Returns YES when there was no error.
static BOOL EZOnnxCheck(OrtStatus *status, NSError **error) {
    if (status == NULL) {
        return YES;
    }
    NSString *message = [NSString stringWithUTF8String:gOrtApi->GetErrorMessage(status)] ?: @"ONNX Runtime error";
    gOrtApi->ReleaseStatus(status);
    if (error) {
        *error = EZOnnxError(message);
    }
    return NO;
}

/// Give back unused CPU arena memory after inference while keeping the model loaded.
static OrtRunOptions *EZOnnxCreateRunOptions(void) {
    OrtRunOptions *options = NULL;
    if (!EZOnnxCheck(gOrtApi->CreateRunOptions(&options), NULL)) {
        return NULL;
    }
    if (!EZOnnxCheck(gOrtApi->AddRunConfigEntry(options, "memory.enable_memory_arena_shrinkage", "cpu:0"), NULL)) {
        gOrtApi->ReleaseRunOptions(options);
        return NULL;
    }
    return options;
}

@interface EZOnnxTensor ()
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSData *data;
@property (nonatomic, copy, readwrite) NSArray<NSNumber *> *shape;
@property (nonatomic, assign, readwrite) EZOnnxElementType elementType;
@end

@implementation EZOnnxTensor
@end

@implementation EZOnnxSession {
    OrtSession *_session;
}

+ (BOOL)isRuntimeAvailable {
    if (@available(macOS 14.0, *)) {
        NSString *path = EZOnnxRuntimePath();
        NSFileManager *fileManager = NSFileManager.defaultManager;
        BOOL isDirectory = NO;
        return path && [fileManager fileExistsAtPath:path isDirectory:&isDirectory] && !isDirectory
            && [fileManager isReadableFileAtPath:path];
    }
    return NO;
}

+ (BOOL)loadRuntime:(NSError **)error {
    static dispatch_once_t onceToken;
    static NSString *loadError = nil;
    dispatch_once(&onceToken, ^{
        if (@available(macOS 14.0, *)) {
        } else {
            loadError = @"Local OCR requires macOS 14 or later.";
            return;
        }
        NSString *path = EZOnnxRuntimePath();
        void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            const char *reason = dlerror();
            loadError = [NSString stringWithFormat:@"ONNX Runtime is not available: %s", reason ?: "not found"];
            return;
        }
        const OrtApiBase *(*getApiBase)(void) = (const OrtApiBase *(*)(void))dlsym(handle, "OrtGetApiBase");
        const OrtApi *api = getApiBase ? getApiBase()->GetApi(ORT_API_VERSION) : NULL;
        if (!api) {
            loadError = @"ONNX Runtime has an unsupported version.";
            return;
        }
        OrtEnv *env = NULL;
        OrtStatus *status = api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "ymtranslate", &env);
        if (status) {
            loadError = [NSString stringWithUTF8String:api->GetErrorMessage(status)];
            api->ReleaseStatus(status);
            return;
        }
        gOrtApi = api;
        gOrtEnv = env;
    });
    if (loadError && error) {
        *error = EZOnnxError(loadError);
    }
    return loadError == nil;
}

- (nullable instancetype)initWithModelPath:(NSString *)modelPath error:(NSError **)error {
    return [self initWithModelPath:modelPath coreMLCachePath:nil error:error];
}

- (nullable instancetype)initWithModelPath:(NSString *)modelPath
                         coreMLCachePath:(nullable NSString *)coreMLCachePath
                                    error:(NSError **)error {
    if (![EZOnnxSession loadRuntime:error]) {
        return nil;
    }
    if (self = [super init]) {
        OrtSessionOptions *options = NULL;
        if (!EZOnnxCheck(gOrtApi->CreateSessionOptions(&options), error)) {
            return nil;
        }
        NSUInteger threads = MIN(MAX(NSProcessInfo.processInfo.activeProcessorCount / 2, 1), 8);
        // Tuning only: a failure here keeps the defaults.
        EZOnnxCheck(gOrtApi->SetIntraOpNumThreads(options, (int)threads), NULL);
        EZOnnxCheck(gOrtApi->SetInterOpNumThreads(options, 1), NULL);
        // Several models run at once (page detection beside bubble OCR): idle pool threads that spin
        // waiting for work take the cores the others need. Measured: a page's OCR 20-38% faster.
        EZOnnxCheck(gOrtApi->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"), NULL);
        EZOnnxCheck(gOrtApi->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL), NULL);
        OrtStatus *status = NULL;
        if (coreMLCachePath) {
            OrtSessionOptions *accelerated = NULL;
            if (EZOnnxCheck(gOrtApi->CloneSessionOptions(options, &accelerated), NULL)) {
                const char *keys[] = {"MLComputeUnits", "ModelFormat", "RequireStaticInputShapes", "ModelCacheDirectory"};
                const char *values[] = {"ALL", "MLProgram", "1", coreMLCachePath.fileSystemRepresentation};
                if (EZOnnxCheck(gOrtApi->SessionOptionsAppendExecutionProvider(accelerated, "CoreML", keys, values, 4), NULL)) {
                    status = gOrtApi->CreateSession(gOrtEnv, modelPath.fileSystemRepresentation, accelerated, &_session);
                    EZOnnxCheck(status, NULL);
                }
                gOrtApi->ReleaseSessionOptions(accelerated);
            }
        }
        status = _session ? NULL : gOrtApi->CreateSession(gOrtEnv, modelPath.fileSystemRepresentation, options, &_session);
        gOrtApi->ReleaseSessionOptions(options);
        if (!EZOnnxCheck(status, error)) {
            return nil;
        }
        _inputNames = [self namesForInputs:YES error:error];
        _outputNames = [self namesForInputs:NO error:error];
        if (!_inputNames || !_outputNames) {
            return nil;
        }
    }
    return self;
}

- (void)dealloc {
    if (_session && gOrtApi) {
        gOrtApi->ReleaseSession(_session);
    }
}

- (nullable NSArray<NSString *> *)namesForInputs:(BOOL)inputs error:(NSError **)error {
    OrtAllocator *allocator = NULL;
    if (!EZOnnxCheck(gOrtApi->GetAllocatorWithDefaultOptions(&allocator), error)) {
        return nil;
    }
    size_t count = 0;
    OrtStatus *countStatus = inputs ? gOrtApi->SessionGetInputCount(_session, &count)
                                    : gOrtApi->SessionGetOutputCount(_session, &count);
    if (!EZOnnxCheck(countStatus, error)) {
        return nil;
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (size_t i = 0; i < count; i++) {
        char *name = NULL;
        OrtStatus *status = inputs ? gOrtApi->SessionGetInputName(_session, i, allocator, &name)
                                   : gOrtApi->SessionGetOutputName(_session, i, allocator, &name);
        if (!EZOnnxCheck(status, error)) {
            return nil;
        }
        [names addObject:[NSString stringWithUTF8String:name] ?: @""];
        allocator->Free(allocator, name);
    }
    return names;
}

- (nullable NSArray<EZOnnxTensor *> *)runWithInputName:(NSString *)inputName
                                                  data:(NSData *)data
                                           elementType:(EZOnnxElementType)elementType
                                                 shape:(NSArray<NSNumber *> *)shape
                                                 error:(NSError **)error {
    OrtMemoryInfo *memoryInfo = NULL;
    if (!EZOnnxCheck(gOrtApi->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memoryInfo), error)) {
        return nil;
    }
    int64_t dims[8];
    size_t dimCount = MIN(shape.count, (NSUInteger)8);
    for (size_t i = 0; i < dimCount; i++) {
        dims[i] = shape[i].longLongValue;
    }
    // ONNX Runtime reads the buffer in place; keep a mutable copy alive for the duration of Run.
    NSMutableData *buffer = [data mutableCopy];
    OrtValue *input = NULL;
    OrtStatus *status = gOrtApi->CreateTensorWithDataAsOrtValue(
        memoryInfo, buffer.mutableBytes, buffer.length, dims, dimCount,
        (ONNXTensorElementDataType)elementType, &input);
    gOrtApi->ReleaseMemoryInfo(memoryInfo);
    if (!EZOnnxCheck(status, error)) {
        return nil;
    }

    size_t outputCount = self.outputNames.count;
    const char *inputNames[1] = {inputName.UTF8String};
    const char **outputNames = calloc(outputCount, sizeof(char *));
    OrtValue **outputs = calloc(outputCount, sizeof(OrtValue *));
    for (size_t i = 0; i < outputCount; i++) {
        outputNames[i] = self.outputNames[i].UTF8String;
    }
    const OrtValue *inputs[1] = {input};
    OrtRunOptions *runOptions = EZOnnxCreateRunOptions();
    status = gOrtApi->Run(_session, runOptions, inputNames, inputs, 1, outputNames, outputCount, outputs);
    if (runOptions) {
        gOrtApi->ReleaseRunOptions(runOptions);
    }
    gOrtApi->ReleaseValue(input);

    NSMutableArray<EZOnnxTensor *> *results = nil;
    if (EZOnnxCheck(status, error)) {
        results = [NSMutableArray array];
        for (size_t i = 0; i < outputCount; i++) {
            EZOnnxTensor *tensor = [self copyTensor:outputs[i] name:self.outputNames[i] error:error];
            if (!tensor) {
                results = nil;
                break;
            }
            [results addObject:tensor];
        }
    }
    for (size_t i = 0; i < outputCount; i++) {
        if (outputs[i]) {
            gOrtApi->ReleaseValue(outputs[i]);
        }
    }
    free(outputs);
    free(outputNames);
    return results;
}

- (nullable EZOnnxTensor *)copyTensor:(OrtValue *)value name:(NSString *)name error:(NSError **)error {
    OrtTensorTypeAndShapeInfo *info = NULL;
    if (!EZOnnxCheck(gOrtApi->GetTensorTypeAndShape(value, &info), error)) {
        return nil;
    }
    size_t dimCount = 0;
    ONNXTensorElementDataType type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
    size_t elementCount = 0;
    BOOL ok = EZOnnxCheck(gOrtApi->GetDimensionsCount(info, &dimCount), error);
    int64_t *dims = calloc(MAX(dimCount, (size_t)1), sizeof(int64_t));
    ok = ok && EZOnnxCheck(gOrtApi->GetDimensions(info, dims, dimCount), error)
        && EZOnnxCheck(gOrtApi->GetTensorElementType(info, &type), error)
        && EZOnnxCheck(gOrtApi->GetTensorShapeElementCount(info, &elementCount), error);
    gOrtApi->ReleaseTensorTypeAndShapeInfo(info);
    if (!ok) {
        free(dims);
        return nil;
    }

    size_t elementSize = 0;
    switch (type) {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT:
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32:
            elementSize = 4;
            break;
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT16:
            elementSize = 2;
            break;
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64:
            elementSize = 8;
            break;
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8:
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL:
            elementSize = 1;
            break;
        default:
            free(dims);
            if (error) {
                *error = EZOnnxError([NSString stringWithFormat:@"Unsupported output type %d", (int)type]);
            }
            return nil;
    }

    void *raw = NULL;
    if (elementCount > 0 && !EZOnnxCheck(gOrtApi->GetTensorMutableData(value, &raw), error)) {
        free(dims);
        return nil;
    }
    NSMutableArray<NSNumber *> *shape = [NSMutableArray array];
    for (size_t i = 0; i < dimCount; i++) {
        [shape addObject:@(dims[i])];
    }
    free(dims);

    EZOnnxTensor *tensor = [[EZOnnxTensor alloc] init];
    tensor.name = name;
    tensor.shape = shape;
    tensor.elementType = (EZOnnxElementType)type;
    tensor.data = elementCount > 0 ? [NSData dataWithBytes:raw length:elementCount * elementSize] : [NSData data];
    return tensor;
}

@end
