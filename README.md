# Poco F6 Pro Custom Turnip Driver (Project Fuzzy GTA V)

Custom **Mesa Turnip (`freedreno` KGSL)** Vulkan driver builder engineered specifically for the **Xiaomi Poco F6 Pro** (**Qualcomm Snapdragon 8 Gen 2 / SM8550-AB**, **Adreno 740 / `FD740`**) running the **Project Fuzzy GTA V Android port (`com.thegwchr.fuzzy`)**.

 Outputs standard **`libadrenotools` (`.zip`)** packages (`meta.json` + `vulkan.ad07xx.so`) ready to import directly into the Fuzzy GTA V launcher (or Winlator / MiceWine / GameHub / Horizon).

---

## Included Hardware & Game Optimizations

1. **Adreno 740 (`FD740`) HyperOS UBWC Fix (`0001`)**
   - Enables `enable_tp_ubwc_flag_hint = True` on `FD740` (`0x43050a01`) to match Xiaomi HyperOS's vendor GPU blob behavior, eliminating vertical stripe/checkerboard texture corruption, black boxes, and Android SurfaceFlinger UI flickering.
   - Also outputs a `LegacyBlob` `.zip` variant (`enable_tp_ubwc_flag_hint = False`) in case your phone runs an older MIUI / HyperOS 1 `v6xx` vendor GPU driver.

2. **Project Fuzzy / GTA V RAGE + DXVK `driconf` Profile (`0002`)**
   - Matches both `DXVK` (all versions) and `GTA5` / `GTAV` / `PlayGTAV` / `fuzzy` application names so optimizations activate even if the port wraps Vulkan with a custom engine string:
     - `tu_override_uncached_as_cache_coherent = true`: Promotes uncached host-visible allocations to Adreno 740 hardware IO-coherent cached RAM (`KGSL_MEMFLAGS_IOCOHERENT | WRITEBACK`), avoiding heavy ARM64 write-combine stalls under x86/D3D11 binary translation.
     - `tu_use_tex_coord_round_nearest_even_mode = true`: Uses D3D11 round-to-nearest-even texture coordinates (fixes blurry minimap/UI/radar seams in GTA V).
     - `tu_emulate_alpha_to_coverage = true`: Fixes broken foliage/grass dithering in RAGE engine.
     - `tu_allow_oob_indirect_ubo_loads = true`: Prevents vertex explosions on RAGE shaders that index constant buffers past declared array bounds across all DXVK versions.
     - `tu_enable_fast_border_color_for_undefined_formats = true`: Enables fast hardware border color for `D24S8` shadow cascades.
     - `tu_autotune_algorithm = prefer_sysmem`: Avoids tile GMEM thrashing on GTA V's heavy deferred MRT passes.

3. **512 KiB Pipeline Suballocator & VSC Stream Warmup (`0003`)**
   - Enlarges `pipeline_suballoc` from 128 KiB to 512 KiB (75% fewer `KGSL_GPUMEM_ALLOC_ID` + `mmap` syscalls while streaming shaders driving across Los Santos) and increases initial VSC draw/primitive stream sizes to avoid early-frame overflow stalls.

4. **KGSL Retired Timestamp Fence Cache (`0004`)**
   - Caches the latest retired KGSL timestamp per draw context in userspace so repeated `vkGetFenceStatus` / zero-timeout `vkWaitForFences` polls from DXVK complete without kernel `ioctl` round-trips.

5. **Snapdragon 8 Gen 2 Compiler Tuning**
   - Compiled with Android NDK `r29` (API 34), **ThinLTO**, and `-march=armv8.2-a+fp16+dotprod+rcpc+crypto -O3` (supported across all Cortex-X3, A715, A710, and A510 cores on SM8550-AB), with unique `DT_SONAME` (`vulkan.ad07xx.so`) so it never collides with Android `skiavk`'s system `vulkan.adreno.so`.

---

## How to Use in Project Fuzzy (`com.thegwchr.fuzzy`) on Poco F6 Pro

1. Copy **`Turnip-PocoF6Pro-A740-GTAV-HyperOS-*.zip`** to your Poco F6 Pro.
2. Open the **Fuzzy GTA V** launcher -> **GPU / Vulkan Driver Settings** -> **Import Driver (`.zip`)** and select the `HyperOS` zip.
   - *Tip:* If you are on an older ROM (`v6xx` Qualcomm blob) and see striped textures, import the **`LegacyBlob`** zip instead (or set `FD_DEV_FEATURES=enable_tp_ubwc_flag_hint=0`).
3. **(Optional) Apply `dxvk.conf`**:
   - Copy [`dxvk.conf`](./dxvk.conf) next to `GTA5.exe` inside `Android/data/com.thegwchr.fuzzy/files/game/` (or set `DXVK_CONFIG_FILE` in launcher env vars). It caps reported VRAM at 4 GB (`dxvk.maxDeviceMemory = 4096`) to prevent Android Low-Memory-Killer crashes during long sessions and enables async pipeline compilation.

### Useful Optional Environment Variables

If your Fuzzy launcher exposes custom environment variables:
```env
DXVK_ASYNC=1
MESA_VK_WSI_PRESENT_MODE=mailbox
```
- If you ever need to test stock UBWC toggle without switching zips:
  - Force UBWC hint ON: `FD_DEV_FEATURES=enable_tp_ubwc_flag_hint=1`
  - Force UBWC hint OFF: `FD_DEV_FEATURES=enable_tp_ubwc_flag_hint=0`

---

## Triggering a New Build

### Via GitHub Actions (Cloud)
```bash
gh workflow run build.yml
# Or build against bleeding-edge Mesa main:
gh workflow run build.yml -f mesa_ref=main
```

### Locally on Linux (Ubuntu 24.04)
```bash
ANDROID_NDK_HOME=/path/to/android-ndk-r29 ./build.sh
```
