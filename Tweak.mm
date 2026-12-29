// Language: Objective-C++ (C++17)
// Filename: Tweak.mm
// Target: Garena Liên Quân Mobile (com.garena.game.kgvn) v1.64.1.14 arm64
// Note: Zero-__TEXT-patch maphack via writable __DATA vtable hook (LVActorLinker::OnFrameSyncEnd)
//       + minimal fishhook stealth + on-device crash logger.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <execinfo.h>
#import <fcntl.h>
#import <objc/runtime.h>
#import <pthread.h>
#import <signal.h>
#import <sys/stat.h>
#import <sys/ucontext.h>
#import <unistd.h>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <errno.h>

extern "C" {
#include "fishhook.h"
}

static char g_log_path[1024] = {0};
static struct sigaction g_prev_sig[32];

static void init_log_path(void) {
    NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count > 0) {
        NSString *p = [docs[0] stringByAppendingPathComponent:@"aov_crash.log"];
        strlcpy(g_log_path, p.UTF8String, sizeof(g_log_path));
    }
}

static void write_crash_report(const char *reason, siginfo_t *info, void *uap) {
    if (g_log_path[0] == '\0') return;
    int fd = open(g_log_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return;

    char buf[1024];
    int len = snprintf(buf, sizeof(buf), "=== AOV CRASH REPORT ===\nReason: %s\n", reason);
    if (info) {
        len += snprintf(buf + len, sizeof(buf) - len,
                        "Signal: %d | Code: %d | FaultAddr: %p\n",
                        info->si_signo, info->si_code, info->si_addr);
    }
    write(fd, buf, (size_t)len);

    if (uap) {
        ucontext_t *uc = (ucontext_t *)uap;
        uint64_t pc = uc->uc_mcontext->__ss.__pc & 0x0000007FFFFFFFFFULL;
        uint64_t lr = uc->uc_mcontext->__ss.__lr & 0x0000007FFFFFFFFFULL;
        Dl_info dpc{}, dlr{};
        dladdr((void *)pc, &dpc);
        dladdr((void *)lr, &dlr);
        int n = snprintf(buf, sizeof(buf),
                         "PC: 0x%llx (%s + 0x%llx)\nLR: 0x%llx (%s + 0x%llx)\n",
                         pc, dpc.dli_fname ? dpc.dli_fname : "?",
                         dpc.dli_fbase ? (pc - (uint64_t)dpc.dli_fbase) : 0ULL,
                         lr, dlr.dli_fname ? dlr.dli_fname : "?",
                         dlr.dli_fbase ? (lr - (uint64_t)dlr.dli_fbase) : 0ULL);
        write(fd, buf, (size_t)n);
    }

    void *frames[24];
    int nframes = backtrace(frames, 24);
    write(fd, "--- Backtrace ---\n", 18);
    backtrace_symbols_fd(frames, nframes, fd);
    close(fd);
}

static void crash_signal_handler(int sig, siginfo_t *info, void *uap) {
    write_crash_report("Fatal Signal", info, uap);
    struct sigaction *prev = (sig >= 0 && sig < 32) ? &g_prev_sig[sig] : nullptr;
    if (prev && (prev->sa_flags & SA_SIGINFO) && prev->sa_sigaction) {
        prev->sa_sigaction(sig, info, uap);
    } else if (prev && prev->sa_handler != SIG_DFL && prev->sa_handler != SIG_IGN) {
        prev->sa_handler(sig);
    } else {
        signal(sig, SIG_DFL);
        raise(sig);
    }
}

static void on_uncaught_ns_exception(NSException *ex) {
    if (g_log_path[0] == '\0') return;
    NSString *msg = [NSString stringWithFormat:
        @"=== AOV OBJC EXCEPTION ===\nName: %@\nReason: %@\nStack:\n%@\n",
        ex.name, ex.reason, [ex.callStackSymbols componentsJoinedByString:@"\n"]];
    [msg writeToFile:[NSString stringWithUTF8String:g_log_path]
          atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static std::atomic<uint64_t> g_main_heartbeat{0};

static void install_crash_logger(void) {
    init_log_path();
    NSSetUncaughtExceptionHandler(&on_uncaught_ns_exception);
    struct sigaction sa{};
    sa.sa_sigaction = crash_signal_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    int sigs[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGTRAP };
    for (int s : sigs) {
        sigaction(s, &sa, &g_prev_sig[s]);
    }
    // Re-arm after CrashSight initializes so our handler stays on top
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        struct sigaction sa2{};
        sa2.sa_sigaction = crash_signal_handler;
        sa2.sa_flags = SA_SIGINFO;
        sigemptyset(&sa2.sa_mask);
        int s2[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGTRAP };
        for (int s : s2) {
            sigaction(s, &sa2, &g_prev_sig[s]);
        }
    });

    // Delayed main-thread hang detector (starts after 20s boot, logs if frozen > 5s)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        while (true) {
            uint64_t before = g_main_heartbeat.load(std::memory_order_relaxed);
            dispatch_async(dispatch_get_main_queue(), ^{
                g_main_heartbeat.fetch_add(1, std::memory_order_relaxed);
            });
            sleep(5);
            uint64_t after = g_main_heartbeat.load(std::memory_order_relaxed);
            if (after == before) {
                write_crash_report("Main-Thread Freeze (>5s)", nullptr, nullptr);
                break;
            }
        }
    });

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (g_log_path[0] == '\0') return;
        NSString *path = [NSString stringWithUTF8String:g_log_path];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return;
        NSString *content = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        if (!content || content.length == 0) return;

        UIViewController *rootVC = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                    if (w.isKeyWindow && w.rootViewController) { rootVC = w.rootViewController; break; }
                }
            }
            if (rootVC) break;
        }
        if (!rootVC) return;

        NSString *preview = content.length > 1800 ? [content substringToIndex:1800] : content;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"AOV Crash Log"
                                                                       message:preview
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Copy Log" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [UIPasteboard generalPasteboard].string = content;
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Clear" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        }]];
        [rootVC presentViewController:alert animated:YES completion:nil];
    });
}

// ============================================================================
// ZERO-__TEXT-PATCH MAPHACK (WRITABLE __DATA VTABLE HOOK ONLY)
// ============================================================================

static uintptr_t g_uf_base = 0;
static void (*orig_OnFrameSyncEnd)(void *self, int dt, void *method) = nullptr;
static void (*fn_LVActorLinker_SetVisible)(void *self, int camp, bool visible, bool force, void *method) = nullptr;
static void (*fn_FogOfWar_DisableShaderFog)(void *self, void *method) = nullptr;
static std::atomic<uint32_t> g_fog_tick{0};

static void hook_LVActorLinker_OnFrameSyncEnd(void *self, int dt, void *method) {
    if (orig_OnFrameSyncEnd) {
        orig_OnFrameSyncEnd(self, dt, method);
    }
    if (!self) return;

    uint32_t tick = g_fog_tick.fetch_add(1, std::memory_order_relaxed);
    if ((tick % 15) == 0) {
        uintptr_t actorRoot = *reinterpret_cast<uintptr_t *>(reinterpret_cast<uint8_t *>(self) + 0x20);
        if (actorRoot > 0x100000000ULL) {
            int32_t actorType = *reinterpret_cast<int32_t *>(actorRoot + 0x68);
            if (actorType == 0 && fn_LVActorLinker_SetVisible) {
                fn_LVActorLinker_SetVisible(self, 1, true, false, nullptr);
                fn_LVActorLinker_SetVisible(self, 2, true, false, nullptr);
            }
        }
    }

    // Avoid calling DisableShaderFogFunction(nullptr, nullptr) if instance method requires valid self;
    // static patch at EnableShaderFogFunction handles fog safely.
}

static uintptr_t find_unity_base(void) {
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; ++i) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "UnityFramework.framework/UnityFramework")) {
            return reinterpret_cast<uintptr_t>(_dyld_get_image_header(i));
        }
    }
    return 0;
}

static void install_data_vtable_hook(void) {
    static constexpr uint64_t kTypeInfoRVAs[] = { 0xd0bdde0, 0xd0bd860, 0xd0bfe28 };
    static constexpr uint64_t RVA_LVActorLinker_OnFrameSync   = 0x4a368f0;
    static constexpr uint64_t RVA_LVActorLinker_SetVisible    = 0x4a3836c;
    static constexpr uint64_t RVA_FogOfWar_DisableShaderFog   = 0x6e69d00;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        while (true) {
            if (!g_uf_base) g_uf_base = find_unity_base();
            if (g_uf_base) {
                // If UnityFramework already has static patch_unity.py applied at 0x4a384bc, skip redundant vtable hook.
                uint32_t insn_4a384bc = *reinterpret_cast<uint32_t *>(g_uf_base + 0x4a384bc);
                if (insn_4a384bc == 0x1490c5f1U) {
                    return;
                }
                uintptr_t target = g_uf_base + RVA_LVActorLinker_OnFrameSync;
                for (uint64_t ti_rva : kTypeInfoRVAs) {
                    uintptr_t klass = *reinterpret_cast<uintptr_t *>(g_uf_base + ti_rva);
                    if (klass > 0x100000000ULL) {
                        for (size_t off = 0x100; off < 0x400; off += sizeof(uintptr_t)) {
                            uintptr_t *slot = reinterpret_cast<uintptr_t *>(klass + off);
                            if (*slot == target) {
                                orig_OnFrameSyncEnd = reinterpret_cast<decltype(orig_OnFrameSyncEnd)>(target);
                                fn_LVActorLinker_SetVisible = reinterpret_cast<decltype(fn_LVActorLinker_SetVisible)>(
                                    g_uf_base + RVA_LVActorLinker_SetVisible);
                                fn_FogOfWar_DisableShaderFog = reinterpret_cast<decltype(fn_FogOfWar_DisableShaderFog)>(
                                    g_uf_base + RVA_FogOfWar_DisableShaderFog);
                                *slot = reinterpret_cast<uintptr_t>(&hook_LVActorLinker_OnFrameSyncEnd);
                                return; // Hooked cleanly in writable __DATA!
                            }
                        }
                    }
                }
            }
            sleep(2);
        }
    });
}

// ============================================================================
// STEALTH LAYER (AnoSDK report suppression + FS/env cloaking)
// ============================================================================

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
    if (is_hidden_fs_path(path)) { errno = ENOENT; return -1; }
    return (orig_access ? orig_access : access)(path, mode);
}

static int (*orig_stat)(const char *, struct stat *) = nullptr;
static int hook_stat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) { errno = ENOENT; return -1; }
    return (orig_stat ? orig_stat : stat)(path, buf);
}

static int (*orig_lstat)(const char *, struct stat *) = nullptr;
static int hook_lstat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) { errno = ENOENT; return -1; }
    return (orig_lstat ? orig_lstat : lstat)(path, buf);
}

static char *(*orig_getenv)(const char *) = nullptr;
static char *hook_getenv(const char *name) {
    if (name && strcmp(name, "DYLD_INSERT_LIBRARIES") == 0) return nullptr;
    return (orig_getenv ? orig_getenv : getenv)(name);
}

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

static void (*orig_exit)(int) = nullptr;
static void hook_exit(int code) {
    Dl_info d{};
    dladdr(__builtin_return_address(0), &d);
    if (!pthread_main_np()) {
        NSLog(@"[AovVisionStealth] blocked bg exit(%d) from %s + 0x%llx", code,
              d.dli_fname ? d.dli_fname : "?",
              d.dli_fbase ? ((uint64_t)__builtin_return_address(0) - (uint64_t)d.dli_fbase) : 0ULL);
        while (true) { sleep(3600); }
    }
    char msg[128];
    snprintf(msg, sizeof(msg), "main exit(%d) from %s + 0x%llx", code,
             d.dli_fname ? d.dli_fname : "?",
             d.dli_fbase ? ((uint64_t)__builtin_return_address(0) - (uint64_t)d.dli_fbase) : 0ULL);
    write_crash_report(msg, nullptr, nullptr);
    (orig_exit ? orig_exit : exit)(code);
}

static void (*orig__exit)(int) = nullptr;
static void hook__exit(int code) {
    Dl_info d{};
    dladdr(__builtin_return_address(0), &d);
    if (!pthread_main_np()) {
        NSLog(@"[AovVisionStealth] blocked bg _exit(%d) from %s + 0x%llx", code,
              d.dli_fname ? d.dli_fname : "?",
              d.dli_fbase ? ((uint64_t)__builtin_return_address(0) - (uint64_t)d.dli_fbase) : 0ULL);
        while (true) { sleep(3600); }
    }
    char msg[128];
    snprintf(msg, sizeof(msg), "main _exit(%d) from %s + 0x%llx", code,
             d.dli_fname ? d.dli_fname : "?",
             d.dli_fbase ? ((uint64_t)__builtin_return_address(0) - (uint64_t)d.dli_fbase) : 0ULL);
    write_crash_report(msg, nullptr, nullptr);
    (orig__exit ? orig__exit : _exit)(code);
}

static void noop_objc_void(id self, SEL _cmd) {}
static BOOL noop_objc_no(id self, SEL _cmd) { return NO; }

static NSString *(*orig_bundleIdentifier)(id self, SEL _cmd) = nullptr;
static NSString *hook_bundleIdentifier(id self, SEL _cmd) {
    NSString *realId = orig_bundleIdentifier ? orig_bundleIdentifier(self, _cmd) : nil;
    if (self == [NSBundle mainBundle]) {
        Dl_info d{};
        if (dladdr(__builtin_return_address(0), &d) && d.dli_fname) {
            if (strstr(d.dli_fname, "anogs") || strstr(d.dli_fname, "anort")) {
                return @"com.garena.game.kgvn";
            }
        }
    }
    return realId;
}

static void install_bundle_id_spoof(void) {
    Method m = class_getInstanceMethod([NSBundle class], @selector(bundleIdentifier));
    if (m) {
        orig_bundleIdentifier = (decltype(orig_bundleIdentifier))method_getImplementation(m);
        method_setImplementation(m, (IMP)hook_bundleIdentifier);
    }
}

static void disable_crashsight_upload(void) {
    Class uploadOp = objc_getClass("CSUploadOperation");
    if (uploadOp) {
        Method m = class_getInstanceMethod(uploadOp, @selector(main));
        if (m) method_setImplementation(m, (IMP)noop_objc_void);
    }
    Class csUtil = objc_getClass("CSUtility");
    if (csUtil) {
        Method m = class_getClassMethod(csUtil, sel_registerName("isAppStore"));
        if (m) method_setImplementation(m, (IMP)noop_objc_no);
    }
}

__attribute__((constructor))
static void aov_stealth_init(void) {
    NSLog(@"[AovVisionStealth] loaded (v2 - __DATA vtable + bundleID spoof)");
    install_crash_logger();
    install_bundle_id_spoof();
    disable_crashsight_upload();
    install_anogs_hooks();

    struct rebinding stealth_rebindings[] = {
        { "access", (void *)hook_access, (void **)&orig_access },
        { "stat",   (void *)hook_stat,   (void **)&orig_stat },
        { "lstat",  (void *)hook_lstat,  (void **)&orig_lstat },
        { "getenv", (void *)hook_getenv, (void **)&orig_getenv },
        { "exit",   (void *)hook_exit,   (void **)&orig_exit },
        { "_exit",  (void *)hook__exit,  (void **)&orig__exit },
    };
    rebind_symbols(stealth_rebindings, sizeof(stealth_rebindings) / sizeof(stealth_rebindings[0]));

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        install_data_vtable_hook();
    });
}
