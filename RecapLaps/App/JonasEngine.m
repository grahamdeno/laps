#import "JonasEngine.h"

#if TARGET_OS_IPHONE
#import <onnxruntime/onnxruntime_c_api.h>

@implementation JonasEngine {
    const OrtApi *_api;
    OrtEnv *_env;
    OrtSession *_session;
}

/// Turns the engine's own failure into an error, and frees it.
- (BOOL)failed:(OrtStatus *)status error:(NSError **)error {
    if (!status) { return NO; }
    if (error) { *error = [NSError errorWithDomain:@"JonasEngine" code:_api->GetErrorCode(status) userInfo:@{NSLocalizedDescriptionKey: @(_api->GetErrorMessage(status))}]; }
    _api->ReleaseStatus(status);
    return YES;
}

- (instancetype)initWithModel:(NSString *)path threads:(int)threads error:(NSError **)error {
    if (!(self = [super init])) { return nil; }
    _api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!_api) {
        if (error) { *error = [NSError errorWithDomain:@"JonasEngine" code:1 userInfo:@{NSLocalizedDescriptionKey: @"The voice engine is the wrong version."}]; }
        return nil;
    }
    OrtSessionOptions *options = NULL;
    BOOL bad = [self failed:_api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "jonas", &_env) error:error]
        || [self failed:_api->CreateSessionOptions(&options) error:error]
        || [self failed:_api->SetIntraOpNumThreads(options, threads) error:error]
        // Same sound, as fast, and a third less memory at its highest (0.69).
        || [self failed:_api->DisableMemPattern(options) error:error]
        || [self failed:_api->CreateSession(_env, path.fileSystemRepresentation, options, &_session) error:error];
    if (options) { _api->ReleaseSessionOptions(options); }
    return bad ? nil : self;
}

- (void)dealloc {
    if (_session) { _api->ReleaseSession(_session); }
    if (_env) { _api->ReleaseEnv(_env); }
}

- (NSArray<NSData *> *)speakTokens:(NSData *)tokens style:(NSData *)style extra:(NSData *)extra speed:(float)speed pitch:(float)pitch ceiling:(float)ceiling error:(NSError **)error {
    const char *names[6] = {"tokens", "style", "speed", "extra", "pitch", "ceiling"};
    const char *wanted[2] = {"audio", "jonas_durations"};
    int64_t count = (int64_t)(tokens.length / sizeof(int64_t));
    int64_t line[2] = {1, count}, look[2] = {1, 256}, one[1] = {1};
    OrtValue *in[6] = {NULL}, *out[2] = {NULL};
    OrtMemoryInfo *memory = NULL;
    OrtRunOptions *run = NULL;
    OrtStatus *(*make)(const OrtMemoryInfo *, void *, size_t, const int64_t *, size_t, ONNXTensorElementDataType, OrtValue **) = _api->CreateTensorWithDataAsOrtValue;
    const ONNXTensorElementDataType f = ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT;
    // The engine only reads these; they outlive the call.
    BOOL bad = [self failed:_api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory) error:error]
        || [self failed:make(memory, (void *)tokens.bytes, tokens.length, line, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &in[0]) error:error]
        || [self failed:make(memory, (void *)style.bytes, style.length, look, 2, f, &in[1]) error:error]
        || [self failed:make(memory, &speed, sizeof(float), one, 1, f, &in[2]) error:error]
        || [self failed:make(memory, (void *)extra.bytes, extra.length, line, 2, f, &in[3]) error:error]
        || [self failed:make(memory, &pitch, sizeof(float), one, 1, f, &in[4]) error:error]
        || [self failed:make(memory, &ceiling, sizeof(float), one, 1, f, &in[5]) error:error]
        // Gives back what it used as soon as it has spoken.
        || [self failed:_api->CreateRunOptions(&run) error:error]
        || [self failed:_api->AddRunConfigEntry(run, "memory.enable_memory_arena_shrinkage", "cpu:0") error:error]
        || [self failed:_api->Run(_session, run, names, (const OrtValue *const *)in, 6, wanted, 2, out) error:error];
    NSMutableArray<NSData *> *result = [NSMutableArray array];
    for (int i = 0; i < 2 && !bad; i++) {
        OrtTensorTypeAndShapeInfo *shape = NULL;
        size_t size = 0;
        void *bytes = NULL;
        bad = [self failed:_api->GetTensorTypeAndShape(out[i], &shape) error:error]
            || [self failed:_api->GetTensorShapeElementCount(shape, &size) error:error]
            || [self failed:_api->GetTensorMutableData(out[i], &bytes) error:error];
        if (shape) { _api->ReleaseTensorTypeAndShapeInfo(shape); }
        if (!bad) { [result addObject:[NSData dataWithBytes:bytes length:size * sizeof(float)]]; }
    }
    for (int i = 0; i < 6; i++) { if (in[i]) { _api->ReleaseValue(in[i]); } }
    for (int i = 0; i < 2; i++) { if (out[i]) { _api->ReleaseValue(out[i]); } }
    if (memory) { _api->ReleaseMemoryInfo(memory); }
    if (run) { _api->ReleaseRunOptions(run); }
    return bad ? nil : result;
}
@end
#endif
