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
    (0x6ff0134, None, bytes.fromhex("20008052c0035fd6"), "ActorLinker::IsVisibleFor -> mov w0, #1; ret"),
    (0x668f894, None, bytes.fromhex("20008052c0035fd6"), "HudComponent3D::IsBloodBarVisible -> mov w0, #1; ret"),
    (0x6e69c7c, None, bytes.fromhex("21000014"),         "FogOfWar::EnableShaderFogFunction -> b DisableShaderFogFunction"),
    (0x5f77d28, bytes.fromhex("f30301aa"), bytes.fromhex("33008052"), "MiniMapTrack_3DUI.InnerData::SetVisible -> mov w19, #1"),
    (0x6666ec4, bytes.fromhex("f50301aa"), bytes.fromhex("21008052"), "HudComponent3D::setPointerVisible -> mov w1, #1"),
    (0x4a38384, bytes.fromhex("f60302aa"), bytes.fromhex("36008052"), "LVActorLinker::SetVisible -> mov w22, #1"),
    (0x4a38690, bytes.fromhex("f30302aa"), bytes.fromhex("33008052"), "LVActorLinker::ForceSetVisible -> mov w19, #1"),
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
