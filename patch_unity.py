#!/usr/bin/env python3
"""
Language: Python 3
Filename: patch_unity.py
Target: Garena Liên Quân Mobile 1.64.1.14 decrypted UnityFramework (cryptid=0)
Note: Applies static ARM64 view/minimap/fog-of-war patches so no runtime __TEXT
      vm_protect or JIT is needed on stock non-jailbroken iOS (Sideloadly).
"""

import shutil
import sys

PATCHES = [
    # (rva, expected_orig_bytes, patch_bytes, description)
    (0x6e69c7c, None, bytes.fromhex("21000014"),         "FogOfWar::EnableShaderFogFunction -> b DisableShaderFogFunction"),
    (0x6e69c80, None, bytes.fromhex("881240f9a80000b4086940b96800003537008052293a6f1717008052273a6f17"), "Hero-only SetVisible cave (ActorType == 0 -> w23=1, else w23=0)"),
    (0x4a384bc, bytes.fromhex("17008052"), bytes.fromhex("f1c59014"), "LVActorLinker::SetVisible false-branch -> b hero_only_cave"),
    (0x9c2d6d0, bytes.fromhex("fd7bbfa9fd030091"), bytes.fromhex("000080d2c0035fd6"), "TDM::TSystem::CheckAppAddress -> mov x0, #0; ret"),
    (0x9c3820c, bytes.fromhex("ff0302d1f85f04a9"), bytes.fromhex("000080d2c0035fd6"), "TDM::TDataMasterReporter::ProcessThread -> mov x0, #0; ret"),
    (0x9c40518, bytes.fromhex("ffc301d1f65704a9"), bytes.fromhex("000080d2c0035fd6"), "TDM::TDataMasterReportManager::ReportProc2 -> mov x0, #0; ret"),
]


def patch_file(uf_path: str, out_path: str | None = None) -> None:
    if out_path and out_path != uf_path:
        shutil.copy2(uf_path, out_path)
        target = out_path
    else:
        target = uf_path

    with open(target, "r+b") as f:
        for rva, expected, new_bytes, desc in PATCHES:
            f.seek(rva)
            cur = f.read(len(new_bytes))
            if expected is not None and cur != expected and cur != new_bytes:
                raise RuntimeError(f"Mismatch at {hex(rva)} ({desc}): got {cur.hex()}, expected {expected.hex()}")
            f.seek(rva)
            f.write(new_bytes)
            print(f"[+] Patched {hex(rva)}: {desc}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python3 patch_unity.py <UnityFramework> [output_path]")
        sys.exit(1)
    patch_file(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
