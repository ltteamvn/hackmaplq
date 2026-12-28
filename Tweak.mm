// Language: Objective-C++ (C++17)
// Filename: Tweak.mm
// Target: Garena Liên Quân Mobile (com.garena.game.kgvn) v1.64.1.14 arm64
// Note: Minimal crash-free stealth layer (AnoSDK report suppression + FS/env cloaking only).

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <unistd.h>
#include <cstring>
#include <errno.h>

extern "C" {
#include "fishhook.h"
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

__attribute__((constructor))
static void aov_stealth_init(void) {
    struct rebinding stealth_rebindings[] = {
        { "access", (void *)hook_access, (void **)&orig_access },
        { "stat",   (void *)hook_stat,   (void **)&orig_stat },
        { "lstat",  (void *)hook_lstat,  (void **)&orig_lstat },
        { "getenv", (void *)hook_getenv, (void **)&orig_getenv },
    };
    rebind_symbols(stealth_rebindings, sizeof(stealth_rebindings) / sizeof(stealth_rebindings[0]));

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        install_anogs_hooks();
    });
}
