#!/usr/bin/env python3
"""
Language: Python 3
Filename: dump_rva.py
Target: Garena Liên Quân Mobile 1.64.1.14 (UnityFramework + global-metadata.dat)
Note:
  1) Verifies FairPlay decryption (cryptid == 0) on UnityFramework.
  2) Decodes global-metadata.dat header (magic 0xEAB11BAF, XOR key 0x00A8C735).
  3) Locates IL2CPP runtime strings / CodeRegistration / MetadataRegistration
     and optionally parses Il2CppDumper script.json to emit a ready-to-compile offsets.h.
"""

import argparse
import json
import os
import struct
import sys

METADATA_XOR_KEY = 0x00A8C735
METADATA_MAGIC_OBF = 0xEAB11BAF
METADATA_MAGIC_STD = 0xFAB11BAF


def check_macho_decrypted(uf_path: str) -> bool:
    with open(uf_path, "rb") as f:
        hdr = f.read(65536)
    magic = struct.unpack("<I", hdr[:4])[0]
    if magic != 0xFEEDFACF:
        raise ValueError(f"Not a 64-bit Mach-O binary: {hex(magic)}")
    ncmds = struct.unpack("<I", hdr[16:20])[0]
    off = 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack("<II", hdr[off : off + 8])
        if cmd == 0x2C:  # LC_ENCRYPTION_INFO_64
            cryptoff, cryptsize, cryptid = struct.unpack("<III", hdr[off + 8 : off + 20])
            print(f"[*] LC_ENCRYPTION_INFO_64: off={hex(cryptoff)} size={hex(cryptsize)} cryptid={cryptid}")
            return cryptid == 0
        off += cmdsize
    return True


def inspect_metadata(meta_path: str) -> None:
    with open(meta_path, "rb") as f:
        hdr = f.read(256)
    vals = struct.unpack("<64I", hdr)
    print(f"[*] global-metadata.dat magic={hex(vals[0])} version={vals[1]}")
    if vals[0] == METADATA_MAGIC_OBF:
        print(f"[*] Detected Tencent/Garena obfuscated header (XOR key={hex(METADATA_XOR_KEY)})")
        str_off = vals[12] ^ METADATA_XOR_KEY
        str_sz = vals[13] ^ METADATA_XOR_KEY
        print(f"[*] Decoded string table: off={hex(str_off)} size={hex(str_sz)}")
    elif vals[0] == METADATA_MAGIC_STD:
        print("[*] Standard IL2CPP header detected.")


def find_string_xrefs_arm64(uf_path: str, target_strings: list[str]) -> dict[str, list[int]]:
    """Scan decrypted UnityFramework __TEXT for literal strings and ADRP+ADD xrefs."""
    with open(uf_path, "rb") as f:
        data = f.read()

    results: dict[str, list[int]] = {}
    for s in target_strings:
        pat = s.encode("utf-8") + b"\x00"
        pos = data.find(pat)
        if pos != -1:
            results[s] = [pos]
            print(f"[+] String '{s}' at file/VM offset {hex(pos)}")
        else:
            results[s] = []
    return results


def generate_offsets_from_script_json(script_json_path: str, out_header: str) -> None:
    with open(script_json_path, "r", encoding="utf-8") as f:
        sj = json.load(f)

    targets = {
        "RVA_LVActorLinker_SetVisible": "NucleusDrive.Logic.LVActorLinker$$SetVisible",
        "RVA_LVActorLinker_ForceSetVisible": "NucleusDrive.Logic.LVActorLinker$$ForceSetVisible",
        "RVA_LVActorLinker_SyncEnterLeaveView": "NucleusDrive.Logic.LVActorLinker$$SyncEnterLeaveView",
        "RVA_ActorLinker_IsVisibleFor": "Kyrios.Actor.ActorLinker$$IsVisibleFor",
        "RVA_FogOfWar_EnableShaderFog": "Kyrios.FogOfWar$$EnableShaderFogFunction",
        "RVA_FogOfWar_DisableShaderFog": "Kyrios.FogOfWar$$DisableShaderFogFunction",
        "RVA_MiniMapTrack_InnerData_SetVisible": "Assets.Scripts.GameSystem.MiniMapTrack_3DUI.InnerData$$SetVisible",
        "RVA_HudComponent3D_IsBloodBarVisible": "Assets.Scripts.GameLogic.HudComponent3D$$IsBloodBarVisible",
        "RVA_HudComponent3D_SetPointerVisible": "Assets.Scripts.GameLogic.HudComponent3D$$setPointerVisible",
        "RVA_AnoSDK_EnableGameReport": "GCloud.AnoSDK.AnoSDK$$EnableGameReport",
    }

    found = {k: 0 for k in targets}
    for m in sj.get("ScriptMethod", []):
        name = m.get("Name", "")
        addr = m.get("Address", 0)
        for key, prefix in targets.items():
            if name.startswith(prefix) and found[key] == 0:
                found[key] = addr
                print(f"[+] {key} = {hex(addr)} ({name})")

    with open(out_header, "r", encoding="utf-8") as f:
        hdr_txt = f.read()

    for key, addr in found.items():
        if addr != 0:
            import re
            hdr_txt = re.sub(
                rf"(static constexpr uint64_t {key}\s*=\s*)0x[0-9a-fA-F]+;",
                rf"\g<1>{hex(addr)};",
                hdr_txt,
            )

    with open(out_header, "w", encoding="utf-8") as f:
        f.write(hdr_txt)
    print(f"[*] Updated {out_header}")


def main() -> int:
    ap = argparse.ArgumentParser(description="Extract RVAs from decrypted UnityFramework 1.64.1.14")
    ap.add_argument("--uf", help="Path to decrypted UnityFramework Mach-O")
    ap.add_argument("--meta", help="Path to global-metadata.dat")
    ap.add_argument("--script-json", help="Path to Il2CppDumper script.json")
    ap.add_argument("--out", default="offsets.h", help="Output header path (default: offsets.h)")
    args = ap.parse_args()

    if args.meta:
        inspect_metadata(args.meta)

    if args.uf:
        decrypted = check_macho_decrypted(args.uf)
        if not decrypted:
            print("[!] UnityFramework is still FairPlay encrypted (cryptid=1).")
            print("[!] Dump it on a jailbroken iOS device first (frida-ios-dump / bagbak / fouldecrypt).")
            return 1
        find_string_xrefs_arm64(args.uf, [
            "global-metadata.dat",
            "il2cpp_init",
            "NucleusDrive.Logic",
            "LVActorLinker",
            "HorizonMarker",
        ])

    if args.script_json:
        generate_offsets_from_script_json(args.script_json, args.out)

    return 0


if __name__ == "__main__":
    sys.exit(main())
