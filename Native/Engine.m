#import <TargetConditionals.h>
#if TARGET_OS_OSX
#include <Python.h>
#else
#import <Python/Python.h>
#endif
#import "Engine.h"

// All network access uses the system trust store. Only public currency quotes are requested.
static PyObject *getQuote(PyObject *module, PyObject *argument) {
    const char *raw = PyUnicode_AsUTF8(argument);
    if (!raw) return NULL;
    NSURL *url = [NSURL URLWithString:@(raw)];
    if (![url.scheme isEqualToString:@"https"] || ![url.host isEqualToString:@"api.frankfurter.dev"]) {
        return PyErr_Format(PyExc_ValueError, "Invalid currency provider");
    }
    __block NSData *received = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    // SQLite provides the offline cache. A quote check should reach the provider.
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:6];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && [(NSHTTPURLResponse *)response statusCode] == 200 && data.length <= 65536) received = data;
        dispatch_semaphore_signal(done);
    }];
    [task resume];
    long timeout;
    Py_BEGIN_ALLOW_THREADS
    timeout = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC));
    Py_END_ALLOW_THREADS
    if (timeout) [task cancel];
    if (timeout || !received) return PyErr_Format(PyExc_OSError, "Quote unavailable");
    return PyBytes_FromStringAndSize(received.bytes, received.length);
}

static PyMethodDef methods[] = {{"get_quote", getQuote, METH_O, NULL}, {NULL, NULL, 0, NULL}};
static struct PyModuleDef network = {PyModuleDef_HEAD_INIT, "checksub_network", NULL, -1, methods};
static PyObject *openNetwork(void) { return PyModule_Create(&network); }

static NSString *uiLanguage;

/// Wording follows the language last pushed with set_ui_language. Before that, the preferred languages decide.
static NSString *engineText(NSString *english, NSString *chinese) {
    NSString *code;
    @synchronized (NSObject.class) { code = uiLanguage; }
    if (code.length == 0) {
        code = @"en";
        for (NSString *identifier in NSLocale.preferredLanguages) {
            if ([identifier hasPrefix:@"zh"]) { code = @"zh-Hans"; break; }
            if ([identifier hasPrefix:@"en"]) break;
        }
    }
    return [code isEqualToString:@"zh-Hans"] ? chinese : english;
}

static NSError *engineError(NSString *message) {
    return [NSError errorWithDomain:@"CheckSub.Ledger" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}

static NSError *pythonError(void) {
    PyObject *exception = PyErr_GetRaisedException();
    PyObject *description = exception ? PyObject_Str(exception) : NULL;
    const char *message = description ? PyUnicode_AsUTF8(description) : NULL;
    NSError *result = engineError(message ? @(message) : engineText(@"Couldn’t open the local ledger.", @"无法打开本机账本。"));
    Py_XDECREF(description);
    Py_XDECREF(exception);
    return result;
}

@implementation LedgerEngine
+ (NSData *)call:(NSString *)operation arguments:(NSArray<NSString *> *)arguments error:(NSError **)error {
    if ([operation isEqualToString:@"set_ui_language"] && arguments.firstObject.length > 0) {
        @synchronized (NSObject.class) { uiLanguage = [arguments.firstObject copy]; }
    }
    static dispatch_once_t once;
    static NSError *failure;
    static PyObject *backend;
    dispatch_once(&once, ^{
        NSString *resources = NSBundle.mainBundle.resourcePath;
        PyPreConfig pre;
        PyPreConfig_InitIsolatedConfig(&pre);
        pre.utf8_mode = 1;
        PyStatus status = Py_PreInitialize(&pre);
        PyConfig config;
        PyConfig_InitIsolatedConfig(&config);
        config.write_bytecode = 0;
        config.install_signal_handlers = 0;
#if PY_VERSION_HEX >= 0x030E0000
        config.use_system_logger = 1;
#endif
        if (PyImport_AppendInittab("checksub_network", openNetwork) < 0) {
            failure = engineError(engineText(@"Couldn’t initialize the exchange-rate module.", @"无法初始化汇率模块。"));
        } else if (!PyStatus_Exception(status)) {
            NSString *home = [resources stringByAppendingPathComponent:@"python"];
            status = PyConfig_SetBytesString(&config, &config.home, home.fileSystemRepresentation);
            if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
        }
        if (PyStatus_Exception(status)) failure = engineError(status.err_msg ? @(status.err_msg) : engineText(@"The runtime failed to start.", @"运行库启动失败。"));
        PyConfig_Clear(&config);
        if (failure) return;
        PyObject *app = PyUnicode_DecodeFSDefault([resources stringByAppendingPathComponent:@"App"].fileSystemRepresentation);
        if (app && PyList_Insert(PySys_GetObject("path"), 0, app) == 0)
            backend = PyImport_ImportModule("ios_backend");
        Py_XDECREF(app);
        if (!backend) failure = pythonError();
        PyEval_SaveThread();
    });
    if (failure) { if (error) *error = failure; return nil; }
    PyGILState_STATE gil = PyGILState_Ensure();
    PyObject *function = PyObject_GetAttrString(backend, operation.UTF8String);
    PyObject *args = PyTuple_New(arguments.count);
    BOOL valid = function && args;
    for (NSUInteger i = 0; valid && i < arguments.count; i++) {
        PyObject *value = PyUnicode_FromString(arguments[i].UTF8String);
        if (value) PyTuple_SET_ITEM(args, i, value);
        else valid = NO;
    }
    PyObject *result = valid ? PyObject_CallObject(function, args) : NULL;
    NSData *data = nil;
    if (result == Py_None) data = NSData.data;
    else if (result && PyBytes_Check(result)) data = [NSData dataWithBytes:PyBytes_AS_STRING(result) length:PyBytes_GET_SIZE(result)];
    if (!data && error) *error = pythonError();
    Py_XDECREF(result);
    Py_XDECREF(args);
    Py_XDECREF(function);
    PyGILState_Release(gil);
    return data;
}
@end
