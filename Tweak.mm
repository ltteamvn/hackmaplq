// Language: Objective-C++ (C++17)
// Filename: Tweak.mm
// Target: Garena Liên Quân Mobile (com.garena.game.kgvn) v1.64.1.14 arm64
// Note: Client-side 5v5 view/minimap/fog-of-war override + AnoSDK/dyld/telemetry stealth layer.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <sys/stat.h>
#import <unistd.h>
#include <atomic>
#include <cstring>
#include <vector>
#include <string>

#include "offsets.h"

#ifdef USE_DOBBY
#include "dobby.h"
static inline void hook_fn(void *sym, void *rep, void **orig) {
    DobbyHook(sym, rep, orig);
}
static inline void *find_sym(const char *image, const char *name) {
    return DobbySymbolResolver(image, name);
}
#else
extern "C" {
    void MSHookFunction(void *symbol, void *replace, void **result);
    void *MSFindSymbol(const void *image, const char *name);
}
static inline void hook_fn(void *sym, void *rep, void **orig) {
    MSHookFunction(sym, rep, orig);
}
static inline void *find_sym(const char *image, const char *name) {
    return MSFindSymbol(nullptr, name);
}
#endif

static std::atomic<bool> g_vision_enabled{true};

// ============================================================================
// 1. STEALTH LAYER (dyld cloaking, FS cloaking, AnoSDK suppression, URL filter)
// ============================================================================

static bool is_hidden_image_name(const char *name) {
    if (!name) return false;
    static const char *kBlocked[] = {
        "AovVisionStealth", "Substrate", "Substitute", "ElleKit",
        "libhooker", "TweakInject", "CydiaSubstrate", "FridaGadget",
        "frida", "cycript", "SSLKillSwitch", "Flex"
    };
    for (const char *pat : kBlocked) {
        if (strcasestr(name, pat) != nullptr) return true;
    }
    return false;
}

static bool is_hidden_fs_path(const char *path) {
    if (!path) return false;
    static const char *kPaths[] = {
        "/var/jb", "/Applications/Cydia.app", "/Applications/Sileo.app",
        "/Applications/Zebra.app", "/Library/MobileSubstrate",
        "/usr/lib/TweakInject", "/usr/bin/sshd", "/etc/apt",
        "/private/var/lib/apt", "/private/var/stash", "/bin/bash"
    };
    for (const char *p : kPaths) {
        if (strncmp(path, p, strlen(p)) == 0) return true;
    }
    return false;
}

static std::vector<uint32_t> build_filtered_dyld_indices(uint32_t (*orig_count)(void),
                                                         const char *(*orig_name)(uint32_t)) {
    std::vector<uint32_t> indices;
    uint32_t total = orig_count();
    indices.reserve(total);
    for (uint32_t i = 0; i < total; ++i) {
        const char *n = orig_name(i);
        if (!is_hidden_image_name(n)) {
            indices.push_back(i);
        }
    }
    return indices;
}

static uint32_t (*orig_dyld_image_count)(void) = nullptr;
static const char *(*orig_dyld_get_image_name)(uint32_t) = nullptr;
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t) = nullptr;
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t) = nullptr;

static uint32_t hook_dyld_image_count(void) {
    auto indices = build_filtered_dyld_indices(orig_dyld_image_count, orig_dyld_get_image_name);
    return static_cast<uint32_t>(indices.size());
}

static const char *hook_dyld_get_image_name(uint32_t idx) {
    auto indices = build_filtered_dyld_indices(orig_dyld_image_count, orig_dyld_get_image_name);
    if (idx >= indices.size()) return nullptr;
    return orig_dyld_get_image_name(indices[idx]);
}

static const struct mach_header *hook_dyld_get_image_header(uint32_t idx) {
    auto indices = build_filtered_dyld_indices(orig_dyld_image_count, orig_dyld_get_image_name);
    if (idx >= indices.size()) return nullptr;
    return orig_dyld_get_image_header(indices[idx]);
}

static intptr_t hook_dyld_get_image_vmaddr_slide(uint32_t idx) {
    auto indices = build_filtered_dyld_indices(orig_dyld_image_count, orig_dyld_get_image_name);
    if (idx >= indices.size()) return 0;
    return orig_dyld_get_image_vmaddr_slide(indices[idx]);
}

static int (*orig_access)(const char *, int) = nullptr;
static int hook_access(const char *path, int mode) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_access(path, mode);
}

static int (*orig_stat)(const char *, struct stat *) = nullptr;
static int hook_stat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_stat(path, buf);
}

static int (*orig_lstat)(const char *, struct stat *) = nullptr;
static int hook_lstat(const char *path, struct stat *buf) {
    if (is_hidden_fs_path(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_lstat(path, buf);
}

static char *(*orig_getenv)(const char *) = nullptr;
static char *hook_getenv(const char *name) {
    if (name && strcmp(name, "DYLD_INSERT_LIBRARIES") == 0) {
        return nullptr;
    }
    return orig_getenv(name);
}

// --- AnoSDK (anogs.framework) Report & Telemetry Suppression ---
static int (*orig_AnoSDKGetReportData)(void *, void *) = nullptr;
static int hook_AnoSDKGetReportData(void *a, void *b) {
    return 0; // Empty report: no client anomaly payload queued
}

static int (*orig_AnoSDKGetReportData2)(void *, void *, void *) = nullptr;
static int hook_AnoSDKGetReportData2(void *a, void *b, void *c) {
    return 0;
}

static int (*orig_AnoSDKGetReportData3)(void *, void *, void *, void *) = nullptr;
static int hook_AnoSDKGetReportData3(void *a, void *b, void *c, void *d) {
    return 0;
}

static int (*orig_AnoSDKGetReportData4)(void *, void *, void *, void *, void *) = nullptr;
static int hook_AnoSDKGetReportData4(void *a, void *b, void *c, void *d, void *e) {
    return 0;
}

static void (*orig_AnoSDKEnableGameReport)(int) = nullptr;
static void hook_AnoSDKEnableGameReport(int enable) {
    if (orig_AnoSDKEnableGameReport) orig_AnoSDKEnableGameReport(0);
}

static void install_anogs_hooks(void) {
    struct { const char *sym; void *rep; void **orig; } targets[] = {
        { "_AnoSDKGetReportData",    (void *)hook_AnoSDKGetReportData,    (void **)&orig_AnoSDKGetReportData },
        { "_AnoSDKGetReportData2",   (void *)hook_AnoSDKGetReportData2,   (void **)&orig_AnoSDKGetReportData2 },
        { "_AnoSDKGetReportData3",   (void *)hook_AnoSDKGetReportData3,   (void **)&orig_AnoSDKGetReportData3 },
        { "_AnoSDKGetReportData4",   (void *)hook_AnoSDKGetReportData4,   (void **)&orig_AnoSDKGetReportData4 },
        { "_AnoSDKEnableGameReport", (void *)hook_AnoSDKEnableGameReport, (void **)&orig_AnoSDKEnableGameReport },
    };
    for (auto &t : targets) {
        void *addr = dlsym(RTLD_DEFAULT, t.sym + 1);
        if (!addr) addr = find_sym("anogs", t.sym);
        if (addr) hook_fn(addr, t.rep, t.orig);
    }
}

// --- NSURLSession Telemetry Filter ---
static bool is_telemetry_url(NSURL *url) {
    if (!url || !url.host) return false;
    NSString *host = url.host.lowercaseString;
    static NSArray<NSString *> *kTelemetryHosts = @[
        @"crashsight", @"tdatamaster", @"beacon", @"tpns", @"anogs", @"bugly"
    ];
    for (NSString *pat in kTelemetryHosts) {
        if ([host containsString:pat]) return true;
    }
    return false;
}

static IMP orig_dataTaskWithRequest = nullptr;
static NSURLSessionDataTask *hook_dataTaskWithRequest(id self, SEL _cmd, NSURLRequest *req,
                                                      void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    if (is_telemetry_url(req.URL)) {
        if (completion) {
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                completion([NSData data], nil, nil);
            });
        }
        return nil;
    }
    using Fn = NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *));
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
// 2. IL2CPP RUNTIME RESOLVER & 5v5 VISION HOOKS (VIEW LAYER ONLY -> ZERO DESYNC)
// ============================================================================

struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct MethodInfo {
    void *methodPointer;
    void *invoker_method;
    const char *name;
    // remaining fields vary by version; only methodPointer & name are used via API
};

using fn_il2cpp_domain_get             = Il2CppDomain *(*)();
using fn_il2cpp_domain_get_assemblies  = const Il2CppAssembly **(*)(const Il2CppDomain *, size_t *);
using fn_il2cpp_assembly_get_image     = const Il2CppImage *(*)(const Il2CppAssembly *);
using fn_il2cpp_class_from_name        = Il2CppClass *(*)(const Il2CppImage *, const char *, const char *);
using fn_il2cpp_class_get_methods      = const MethodInfo *(*)(Il2CppClass *, void **);
using fn_il2cpp_method_get_name        = const char *(*)(const MethodInfo *);

static uintptr_t find_unity_framework_base(void) {
    uint32_t count = orig_dyld_image_count ? orig_dyld_image_count() : _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const char *name = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : _dyld_get_image_name(i);
        if (name && strstr(name, "UnityFramework.framework/UnityFramework")) {
            return reinterpret_cast<uintptr_t>(
                orig_dyld_get_image_header ? orig_dyld_get_image_header(i) : _dyld_get_image_header(i));
        }
    }
    return 0;
}

// --- View/Minimap/Fog Hook Implementations (ARM64 ABI verified for 1.64.1.14) ---
static void (*orig_LVActorLinker_SetVisible)(void *self, int camp, bool visible, bool force, void *method) = nullptr;
static void hook_LVActorLinker_SetVisible(void *self, int camp, bool visible, bool force, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        visible = true;
    }
    orig_LVActorLinker_SetVisible(self, camp, visible, force, method);
}

static void (*orig_LVActorLinker_ForceSetVisible)(void *self, int camp, bool visible, void *method) = nullptr;
static void hook_LVActorLinker_ForceSetVisible(void *self, int camp, bool visible, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        visible = true;
    }
    orig_LVActorLinker_ForceSetVisible(self, camp, visible, method);
}

static bool (*orig_ActorLinker_IsVisibleFor)(void *self, int camp, void *method) = nullptr;
static bool hook_ActorLinker_IsVisibleFor(void *self, int camp, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        return true;
    }
    return orig_ActorLinker_IsVisibleFor(self, camp, method);
}

static void (*orig_FogOfWar_EnableShaderFog)(void *self, void *method) = nullptr;
static void (*orig_FogOfWar_DisableShaderFog)(void *self, void *method) = nullptr;
static void hook_FogOfWar_EnableShaderFog(void *self, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed) && orig_FogOfWar_DisableShaderFog) {
        orig_FogOfWar_DisableShaderFog(self, method);
        return;
    }
    orig_FogOfWar_EnableShaderFog(self, method);
}

static void (*orig_MiniMapTrack_SetVisible)(void *self, bool visible, void *method) = nullptr;
static void hook_MiniMapTrack_SetVisible(void *self, bool visible, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        visible = true;
    }
    orig_MiniMapTrack_SetVisible(self, visible, method);
}

static bool (*orig_Hud_IsBloodBarVisible)(void *self, void *method) = nullptr;
static bool hook_Hud_IsBloodBarVisible(void *self, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        return true;
    }
    return orig_Hud_IsBloodBarVisible(self, method);
}

static void (*orig_Hud_SetPointerVisible)(void *self, bool visible, bool force, void *method) = nullptr;
static void hook_Hud_SetPointerVisible(void *self, bool visible, bool force, void *method) {
    if (g_vision_enabled.load(std::memory_order_relaxed)) {
        visible = true;
    }
    orig_Hud_SetPointerVisible(self, visible, force, method);
}

static void *resolve_il2cpp_method_ptr(uintptr_t uf_base, const char *ns, const char *klass_name, const char *method_name) {
    if (Offsets::RVA_il2cpp_domain_get == 0 ||
        Offsets::RVA_il2cpp_domain_get_assemblies == 0 ||
        Offsets::RVA_il2cpp_assembly_get_image == 0 ||
        Offsets::RVA_il2cpp_class_from_name == 0 ||
        Offsets::RVA_il2cpp_class_get_methods == 0 ||
        Offsets::RVA_il2cpp_method_get_name == 0) {
        return nullptr;
    }

    auto domain_get       = reinterpret_cast<fn_il2cpp_domain_get>(uf_base + Offsets::RVA_il2cpp_domain_get);
    auto get_assemblies   = reinterpret_cast<fn_il2cpp_domain_get_assemblies>(uf_base + Offsets::RVA_il2cpp_domain_get_assemblies);
    auto get_image        = reinterpret_cast<fn_il2cpp_assembly_get_image>(uf_base + Offsets::RVA_il2cpp_assembly_get_image);
    auto class_from_name  = reinterpret_cast<fn_il2cpp_class_from_name>(uf_base + Offsets::RVA_il2cpp_class_from_name);
    auto class_get_meths  = reinterpret_cast<fn_il2cpp_class_get_methods>(uf_base + Offsets::RVA_il2cpp_class_get_methods);
    auto method_get_name  = reinterpret_cast<fn_il2cpp_method_get_name>(uf_base + Offsets::RVA_il2cpp_method_get_name);

    Il2CppDomain *domain = domain_get();
    if (!domain) return nullptr;

    size_t count = 0;
    const Il2CppAssembly **assemblies = get_assemblies(domain, &count);
    for (size_t i = 0; i < count; ++i) {
        const Il2CppImage *img = get_image(assemblies[i]);
        if (!img) continue;
        Il2CppClass *klass = class_from_name(img, ns, klass_name);
        if (!klass) continue;

        void *iter = nullptr;
        while (const MethodInfo *m = class_get_meths(klass, &iter)) {
            const char *mname = method_get_name(m);
            if (mname && strcmp(mname, method_name) == 0 && m->methodPointer) {
                return m->methodPointer;
            }
        }
    }
    return nullptr;
}

static void hook_target(uintptr_t uf_base, uint64_t rva_fallback,
                        const char *ns, const char *klass_name, const char *method_name,
                        void *replacement, void **original) {
    void *target = resolve_il2cpp_method_ptr(uf_base, ns, klass_name, method_name);
    if (!target && rva_fallback != 0) {
        target = reinterpret_cast<void *>(uf_base + rva_fallback);
    }
    if (target) {
        hook_fn(target, replacement, original);
    }
}

static void install_vision_hooks(void) {
    uintptr_t uf_base = find_unity_framework_base();
    if (!uf_base) return;

    // Resolve DisableShaderFogFunction pointer first so EnableShaderFog can call it
    orig_FogOfWar_DisableShaderFog = reinterpret_cast<decltype(orig_FogOfWar_DisableShaderFog)>(
        resolve_il2cpp_method_ptr(uf_base, "Kyrios", "FogOfWar", "DisableShaderFogFunction"));
    if (!orig_FogOfWar_DisableShaderFog && Offsets::RVA_FogOfWar_DisableShaderFog != 0) {
        orig_FogOfWar_DisableShaderFog = reinterpret_cast<decltype(orig_FogOfWar_DisableShaderFog)>(
            uf_base + Offsets::RVA_FogOfWar_DisableShaderFog);
    }

    hook_target(uf_base, Offsets::RVA_LVActorLinker_SetVisible,
                "NucleusDrive.Logic", "LVActorLinker", "SetVisible",
                (void *)hook_LVActorLinker_SetVisible, (void **)&orig_LVActorLinker_SetVisible);

    hook_target(uf_base, Offsets::RVA_LVActorLinker_ForceSetVisible,
                "NucleusDrive.Logic", "LVActorLinker", "ForceSetVisible",
                (void *)hook_LVActorLinker_ForceSetVisible, (void **)&orig_LVActorLinker_ForceSetVisible);

    hook_target(uf_base, Offsets::RVA_ActorLinker_IsVisibleFor,
                "Kyrios.Actor", "ActorLinker", "IsVisibleFor",
                (void *)hook_ActorLinker_IsVisibleFor, (void **)&orig_ActorLinker_IsVisibleFor);

    hook_target(uf_base, Offsets::RVA_FogOfWar_EnableShaderFog,
                "Kyrios", "FogOfWar", "EnableShaderFogFunction",
                (void *)hook_FogOfWar_EnableShaderFog, (void **)&orig_FogOfWar_EnableShaderFog);

    hook_target(uf_base, Offsets::RVA_MiniMapTrack_InnerData_SetVisible,
                "Assets.Scripts.GameSystem", "MiniMapTrack_3DUI/InnerData", "SetVisible",
                (void *)hook_MiniMapTrack_SetVisible, (void **)&orig_MiniMapTrack_SetVisible);

    hook_target(uf_base, Offsets::RVA_HudComponent3D_IsBloodBarVisible,
                "Assets.Scripts.GameLogic", "HudComponent3D", "IsBloodBarVisible",
                (void *)hook_Hud_IsBloodBarVisible, (void **)&orig_Hud_IsBloodBarVisible);

    hook_target(uf_base, Offsets::RVA_HudComponent3D_SetPointerVisible,
                "Assets.Scripts.GameLogic", "HudComponent3D", "setPointerVisible",
                (void *)hook_Hud_SetPointerVisible, (void **)&orig_Hud_SetPointerVisible);
}

// ============================================================================
// 3. STEALTH GESTURE TOGGLE (3-finger double-tap, no visible watermark)
// ============================================================================

@interface AovGestureHandler : NSObject
+ (void)install;
@end

@implementation AovGestureHandler
+ (void)install {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = UIApplication.sharedApplication.keyWindow;
        if (!win) {
            for (UIWindow *w in UIApplication.sharedApplication.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
        }
        if (!win) return;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
            initWithTarget:self action:@selector(onToggle:)];
        tap.numberOfTouchesRequired = 3;
        tap.numberOfTapsRequired = 2;
        [win addGestureRecognizer:tap];
    });
}

+ (void)onToggle:(UITapGestureRecognizer *)sender {
    if (sender.state == UIGestureRecognizerStateEnded) {
        bool next = !g_vision_enabled.load();
        g_vision_enabled.store(next);
    }
}
@end

// ============================================================================
// 4. CONSTRUCTOR ENTRYPOINT
// ============================================================================

__attribute__((constructor))
static void aov_stealth_init(void) {
    // Install dyld & FS cloaking before anogs/anort initialize
    hook_fn((void *)_dyld_image_count,            (void *)hook_dyld_image_count,            (void **)&orig_dyld_image_count);
    hook_fn((void *)_dyld_get_image_name,         (void *)hook_dyld_get_image_name,         (void **)&orig_dyld_get_image_name);
    hook_fn((void *)_dyld_get_image_header,       (void *)hook_dyld_get_image_header,       (void **)&orig_dyld_get_image_header);
    hook_fn((void *)_dyld_get_image_vmaddr_slide, (void *)hook_dyld_get_image_vmaddr_slide, (void **)&orig_dyld_get_image_vmaddr_slide);

    hook_fn((void *)access, (void *)hook_access, (void **)&orig_access);
    hook_fn((void *)stat,   (void *)hook_stat,   (void **)&orig_stat);
    hook_fn((void *)lstat,  (void *)hook_lstat,  (void **)&orig_lstat);
    hook_fn((void *)getenv, (void *)hook_getenv, (void **)&orig_getenv);

    install_url_filter();

    // Wait briefly for UnityFramework & anogs to finish loading/IL2CPP init
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        install_anogs_hooks();
        install_vision_hooks();
        [AovGestureHandler install];
    });
}
