// Language: Objective-C++ (C++17)
// Filename: Tweak.mm
// Target: Garena Liên Quân Mobile (com.garena.game.kgvn) v1.64.1.14 arm64
// Note: Zero-JIT stealth layer (fishhook + ObjC swizzling) for Sideloadly/non-jailbroken iOS.

#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <pthread.h>
#import <sys/stat.h>
#import <unistd.h>
#include <cstring>
#include <errno.h>

extern "C" {
#include "fishhook.h"
}

// ============================================================================
// 1. STEALTH LAYER (dyld cloaking, FS cloaking, AnoSDK suppression, URL filter)
// ============================================================================

static bool is_hidden_image_name(const char *name) {
    if (!name) return false;
    return strcasestr(name, "AovVisionStealth") != nullptr ||
           strcasestr(name, "Substrate") != nullptr ||
           strcasestr(name, "ElleKit") != nullptr ||
           strcasestr(name, "Frida") != nullptr;
}

static bool is_hidden_fs_path(const char *path) {
    if (!path) return false;
    static const char *kPaths[] = {
        "/var/jb", "/Applications/Cydia.app", "/Applications/Sileo.app",
        "/Library/MobileSubstrate", "/usr/lib/TweakInject", "/etc/apt"
    };
    for (const char *p : kPaths) {
        if (strncmp(path, p, strlen(p)) == 0) return true;
    }
    return false;
}

static uint32_t (*orig_dyld_image_count)(void) = nullptr;
static const char *(*orig_dyld_get_image_name)(uint32_t) = nullptr;

// Fast, zero-allocation image name masking (preserves dyld index count stability)
static const char *hook_dyld_get_image_name(uint32_t idx) {
    auto fn = orig_dyld_get_image_name ? orig_dyld_get_image_name : _dyld_get_image_name;
    const char *name = fn(idx);
    if (is_hidden_image_name(name)) {
        return "/usr/lib/libSystem.B.dylib";
    }
    return name;
}

static int (*orig_access)(const char *, int) = nullptr;
static int hook_access(const char *path, int mode) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return (orig_access ? orig_access : access)(path, mode);
}

static int (*orig_stat)(const char *, struct stat *) = nullptr;
static int hook_stat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return (orig_stat ? orig_stat : stat)(path, buf);
}

static int (*orig_lstat)(const char *, struct stat *) = nullptr;
static int hook_lstat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return (orig_lstat ? orig_lstat : lstat)(path, buf);
}

static char *(*orig_getenv)(const char *) = nullptr;
static char *hook_getenv(const char *name) {
    if (name && strcmp(name, "DYLD_INSERT_LIBRARIES") == 0) {
        return nullptr;
    }
    return (orig_getenv ? orig_getenv : getenv)(name);
}

static void *noop_thread(void *) {
    return nullptr;
}

// Redirect background integrity/watchdog threads spawned by anogs or anort to a safe no-op thread
static int (*orig_pthread_create)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *) = nullptr;
static int hook_pthread_create(pthread_t *thread, const pthread_attr_t *attr, void *(*start_routine)(void *), void *arg) {
    auto fn = orig_pthread_create ? orig_pthread_create : pthread_create;
    Dl_info info{};
    if (dladdr(__builtin_return_address(0), &info) && info.dli_fname) {
        if (strstr(info.dli_fname, "/anogs") || strstr(info.dli_fname, "/anort")) {
            return fn(thread, attr, noop_thread, nullptr);
        }
    }
    return fn(thread, attr, start_routine, arg);
}

// --- AnoSDK (anogs.framework) Report Suppression ---
static void *(*orig_AnoSDKGetReportData)(void *, void *) = nullptr;
static void *hook_AnoSDKGetReportData(void *a, void *b) { return nullptr; }

static void *(*orig_AnoSDKGetReportData2)(void *, void *, void *) = nullptr;
static void *hook_AnoSDKGetReportData2(void *a, void *b, void *c) { return nullptr; }

static void *(*orig_AnoSDKGetReportData3)(void *, void *, void *, void *) = nullptr;
static void *hook_AnoSDKGetReportData3(void *a, void *b, void *c, void *d) { return nullptr; }

static void *(*orig_AnoSDKGetReportData4)(void *, void *, void *, void *, void *) = nullptr;
static void *hook_AnoSDKGetReportData4(void *a, void *b, void *c, void *d, void *e) { return nullptr; }

static void (*orig_AnoSDKEnableGameReport)(int) = nullptr;
static void hook_AnoSDKEnableGameReport(int enable) {
    if (orig_AnoSDKEnableGameReport) orig_AnoSDKEnableGameReport(0);
}

static void install_anogs_hooks(void) {
    struct rebinding rebindings[] = {
        { "AnoSDKGetReportData",    (void *)hook_AnoSDKGetReportData,    (void **)&orig_AnoSDKGetReportData },
        { "AnoSDKGetReportData2",   (void *)hook_AnoSDKGetReportData2,   (void **)&orig_AnoSDKGetReportData2 },
        { "AnoSDKGetReportData3",   (void *)hook_AnoSDKGetReportData3,   (void **)&orig_AnoSDKGetReportData3 },
        { "AnoSDKGetReportData4",   (void *)hook_AnoSDKGetReportData4,   (void **)&orig_AnoSDKGetReportData4 },
        { "AnoSDKEnableGameReport", (void *)hook_AnoSDKEnableGameReport, (void **)&orig_AnoSDKEnableGameReport },
    };
    rebind_symbols(rebindings, sizeof(rebindings) / sizeof(rebindings[0]));
}

// --- NSURLSession Telemetry Filter ---
static bool is_telemetry_url(NSURL *url) {
    if (!url || !url.host) return false;
    NSString *host = url.host.lowercaseString;
    return [host containsString:@"crashsight"] ||
           [host containsString:@"tdatamaster"] ||
           [host containsString:@"anogs"] ||
           [host containsString:@"bugly"];
}

static IMP orig_dataTaskWithRequest = nullptr;
static NSURLSessionDataTask *hook_dataTaskWithRequest(id self, SEL _cmd, NSURLRequest *req,
                                                      void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    using Fn = NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *));
    if (req && is_telemetry_url(req.URL)) {
        NSURLRequest *sinkReq = [NSURLRequest requestWithURL:[NSURL URLWithString:@"http://127.0.0.1:1/"]];
        return ((Fn)orig_dataTaskWithRequest)(self, _cmd, sinkReq, completion);
    }
    return ((Fn)orig_dataTaskWithRequest)(self, _cmd, req, completion);
}

static void install_url_filter(void) {
    Class cls = [NSURLSession class];
    Method m = class_getInstanceMethod(cls, @selector(dataTaskWithRequest:completionHandler:));
    if (m) {
        orig_dataTaskWithRequest = method_setImplementation(m, (IMP)hook_dataTaskWithRequest);
    }
}

// ============================================================================
// 2. CONSTRUCTOR ENTRYPOINT
// ============================================================================

__attribute__((constructor))
static void aov_stealth_init(void) {
    struct rebinding stealth_rebindings[] = {
        { "_dyld_get_image_name", (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name },
        { "access",               (void *)hook_access,               (void **)&orig_access },
        { "stat",                 (void *)hook_stat,                 (void **)&orig_stat },
        { "lstat",                (void *)hook_lstat,                (void **)&orig_lstat },
        { "getenv",               (void *)hook_getenv,               (void **)&orig_getenv },
        { "pthread_create",       (void *)hook_pthread_create,       (void **)&orig_pthread_create },
    };
    rebind_symbols(stealth_rebindings, sizeof(stealth_rebindings) / sizeof(stealth_rebindings[0]));

    install_url_filter();

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        install_anogs_hooks();
    });
}
