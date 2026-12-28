# AovVisionStealth — Liên Quân Mobile 1.64.1.14 (iOS arm64)

## 1. Kết quả phân tích IPA (`Garena Liên Quân Mobile_1.64.1.14.ipa`)
- **Bundle ID**: `com.garena.game.kgvn` (`1.64.11810130` / `1.64.1.1810130`, `MinimumOSVersion: 13.0`)
- **FairPlay DRM**: `kgvn`, `UnityFramework`, `anogs`, `anort` đều có `LC_ENCRYPTION_INFO_64 cryptid = 1` trong file `.ipa` gốc trên đĩa.
- **Metadata (`Data/Managed/Metadata/global-metadata.dat`)**:
  - Header obfuscated: `magic = 0xEAB11BAF`, `version = 29`, các offset/size trường `[2..48]` bị XOR với `0x00A8C735` và đảo thứ tự trường.
  - Bảng chuỗi (`stringOffset = 0xbf1f40`, `size = 0xab509f`) hoàn toàn ở dạng plaintext.

## 2. Cơ chế hiển thị toàn bản đồ 5v5 (Zero Lockstep Desync)
Liên Quân Mobile dùng kiến trúc đồng bộ **Lockstep (`GCloud.LockStep` / `IFrameSynchr`)**. Nếu sửa trực tiếp tầng logic (`NucleusDrive.Logic.LActorRoot.IsVisibleFor` hoặc `HorizonMarker`), thuật toán chọn mục tiêu/auto-attack sẽ lệch frame hash với server và gây **Out of Sync**.

`Tweak.mm` chỉ can thiệp **tầng hiển thị (View / Minimap / Fog-of-War)** ở phía client:
1. `NucleusDrive.Logic.LVActorLinker::SetVisible` & `ForceSetVisible` → luôn giữ `visible = true` cho model tướng địch trên máy local.
2. `Kyrios.Actor.ActorLinker::IsVisibleFor` → trả về `true` cho camera/UI.
3. `Kyrios.FogOfWar::EnableShaderFogFunction` → chuyển hướng sang `DisableShaderFogFunction` để tắt lớp sương mù che bụi/bản đồ.
4. `Assets.Scripts.GameSystem.MiniMapTrack_3DUI.InnerData::SetVisible` → luôn hiển thị icon tướng địch trên minimap và big map 5v5.
5. `Assets.Scripts.GameLogic.HudComponent3D::IsBloodBarVisible` & `setPointerVisible` → hiển thị thanh máu và mũi tên chỉ hướng ngoài màn hình.
- **Bật/Tắt nhanh**: Chạm **3 ngón tay 2 lần** (3-finger double-tap) trên màn hình trận đấu.

## 3. Cơ chế ẩn dấu vết phía Server & Anti-Cheat (`anogs` / `anort`)
- **Chặn báo cáo `AnoSDK` (`anogs.framework`)**: Hook `_AnoSDKGetReportData`, `_AnoSDKGetReportData2`, `_AnoSDKGetReportData3`, `_AnoSDKGetReportData4` trả về `0` (rỗng) và `_AnoSDKEnableGameReport(0)` để ngăn client đóng gói dữ liệu bất thường gửi kèm packet lên game server.
- **Ẩn dylib khỏi `dyld`**: Hook `_dyld_image_count`, `_dyld_get_image_name`, `_dyld_get_image_header`, `_dyld_get_image_vmaddr_slide` lọc bỏ `AovVisionStealth`, `Substrate`, `ElleKit`, `libhooker`, `Frida`, `TweakInject`.
- **Ẩn Jailbreak / Biến môi trường**: Hook `access`, `stat`, `lstat`, `getenv("DYLD_INSERT_LIBRARIES")`.
- **Lọc Telemetry HTTP(S)**: Swizzle `NSURLSession dataTaskWithRequest:completionHandler:` để drop các request gửi tới `crashsight`, `tdatamaster`, `beacon`, `tpns`, `anogs`, `bugly`.
- **Không sửa packet Lockstep**: Dữ liệu vị trí/hành động gửi lên server 5v5 giữ nguyên 100% nguyên bản.

## 4. Quy trình build & cài đặt
1. **Dump giải mã FairPlay trên iPhone Jailbreak** (bắt buộc vì `cryptid=1` trong `.ipa` gốc):
   ```bash
   # Dùng frida-ios-dump hoặc fouldecrypt trên thiết bị
   python3 dump.py "Liên Quân Mobile"
   ```
2. **Trích xuất RVA từ `UnityFramework` đã giải mã**:
   - Chạy `Il2CppDumper` (hoặc script tương đương) trên `UnityFramework` đã decrypt + `global-metadata.dat` (sau khi giải mã header XOR `0x00A8C735`, magic `0xFAB11BAF`) để lấy `script.json`.
   - Cập nhật tự động vào `offsets.h`:
     ```bash
     python3 dump_rva.py --uf /path/to/UnityFramework --meta ../work/global-metadata.dat --script-json /path/to/script.json --out offsets.h
     ```
3. **Biên dịch `.dylib` bằng Theos**:
   ```bash
   make package FINALPACKAGE=1
   ```
4. **Cài đặt**:
   - Máy Jailbreak: cài trực tiếp file `.deb` trong `packages/`.
   - Máy Non-Jailbreak (TrollStore / Sideload): inject `AovVisionStealth.dylib` vào `.ipa` đã decrypt bằng `insert_dylib` / `Sideloadly` / `Esign` và ký lại.
