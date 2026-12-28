// Language: C/C++ Header
// Filename: offsets.h
// Target: Garena Liên Quân Mobile (com.garena.game.kgvn) v1.64.1.14 (1.64.1.1810130) arm64
// Note: Populate IL2CPP API RVAs from dump_rva.py after FairPlay decryption of UnityFramework.
//       Target gameplay/UI methods are resolved dynamically at runtime via il2cpp_class_get_methods
//       when IL2CPP API RVAs are populated, OR via direct method RVAs if provided below.

#pragma once
#include <stdint.h>

namespace Offsets {
    // -------------------------------------------------------------------------
    // 1. IL2CPP Core Runtime APIs inside UnityFramework (stripped from SYMTAB)
    //    Run `python3 dump_rva.py /path/to/decrypted/UnityFramework` on device/Mac
    //    to auto-fill these RVAs for build 1.64.1.14.
    // -------------------------------------------------------------------------
    static constexpr uint64_t RVA_il2cpp_domain_get                 = 0x0;
    static constexpr uint64_t RVA_il2cpp_domain_get_assemblies      = 0x0;
    static constexpr uint64_t RVA_il2cpp_assembly_get_image         = 0x0;
    static constexpr uint64_t RVA_il2cpp_class_from_name            = 0x0;
    static constexpr uint64_t RVA_il2cpp_class_get_methods          = 0x0;
    static constexpr uint64_t RVA_il2cpp_method_get_name            = 0x0;
    static constexpr uint64_t RVA_il2cpp_method_get_param_count     = 0x0;
    static constexpr uint64_t RVA_il2cpp_class_get_field_from_name  = 0x0;
    static constexpr uint64_t RVA_il2cpp_field_get_offset           = 0x0;

    // -------------------------------------------------------------------------
    // 2. Direct Method RVA Fallbacks (optional; used if IL2CPP API RVAs == 0)
    //    Populated automatically by dump_rva.py from script.json / Il2CppDumper
    // -------------------------------------------------------------------------
    static constexpr uint64_t RVA_LVActorLinker_SetVisible          = 0x4a3836c;
    static constexpr uint64_t RVA_LVActorLinker_ForceSetVisible     = 0x4a38678;
    static constexpr uint64_t RVA_LVActorLinker_SyncEnterLeaveView  = 0x4a34654;
    static constexpr uint64_t RVA_ActorLinker_IsVisibleFor          = 0x6ff0134;
    static constexpr uint64_t RVA_FogOfWar_EnableShaderFog          = 0x6e69c7c;
    static constexpr uint64_t RVA_FogOfWar_DisableShaderFog         = 0x6e69d00;
    static constexpr uint64_t RVA_MiniMapTrack_InnerData_SetVisible = 0x5f77d18;
    static constexpr uint64_t RVA_HudComponent3D_IsBloodBarVisible  = 0x668f894;
    static constexpr uint64_t RVA_HudComponent3D_SetPointerVisible  = 0x6666ea8;
    static constexpr uint64_t RVA_AnoSDK_EnableGameReport           = 0x0;
}
