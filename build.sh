#!/usr/bin/env bash
# Cross-compile Mesa Turnip Vulkan driver tuned for Poco F6 Pro (Snapdragon 8 Gen 2 / Adreno 740)
# and Project Fuzzy GTA V (com.thegwchr.fuzzy / DXVK).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=config.env
source "$ROOT/config.env"

REF="${1:-$MESA_REF}"
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to your extracted Android NDK directory}"

WORK="$ROOT/work"
OUT="$ROOT/dist"
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"

echo "==> Cloning Mesa ($REF) from $MESA_REPO"
if ! git clone --depth 1 --branch "$REF" "$MESA_REPO" "$WORK/mesa" 2>/dev/null; then
  git clone "$MESA_REPO" "$WORK/mesa"
  git -C "$WORK/mesa" checkout "$REF"
fi

cd "$WORK/mesa"
MESA_SHA="$(git rev-parse --short HEAD)"
MESA_VER="$(tr -d '[:space:]' < VERSION)"
git config user.name "turnip-builder"
git config user.email "turnip-builder@localhost"

explain_patch_failure() {
  local p="$1" rej f start
  echo
  echo "==================== PATCH FAILURE: $(basename "$p") ===================="
  git apply --reject --whitespace=nowarn "$p" 2>&1 | head -n 50 || true
  for rej in $(git ls-files --others --exclude-standard | grep '\.rej$' || true); do
    f="${rej%.rej}"
    echo "---- rejected hunks ($rej):"
    cat "$rej"
    for start in $(grep -o '^@@ -[0-9]*' "$rej" | tr -d '@ -'); do
      local s=$((start > 30 ? start - 30 : 1))
      echo "---- current upstream $f (lines $s..$((start + 80))):"
      sed -n "${s},$((start + 80))p" "$f"
    done
  done
  echo "======================================================================="
  git checkout -q -- . 2>/dev/null || true
  git clean -fdq 2>/dev/null || true
}

echo "==> Applying Poco F6 Pro (A740) + Fuzzy GTA V patches"
shopt -s nullglob
FAILED_PATCHES=()
for p in "$ROOT"/patches/*.patch "$ROOT"/patches/*.diff; do
  echo "   + $(basename "$p")"
  if ! git am --3way "$p" >/dev/null 2>&1; then
    git am --abort 2>/dev/null || true
    if ! git apply --3way --index "$p" >/dev/null 2>&1; then
      FAILED_PATCHES+=("$(basename "$p")")
      explain_patch_failure "$p"
    else
      git commit -qm "applied $(basename "$p")"
    fi
  fi
done
if [ "${#FAILED_PATCHES[@]}" -gt 0 ]; then
  echo "ERROR: Patches failed to apply cleanly: ${FAILED_PATCHES[*]}"
  exit 1
fi

# Detect host NDK prebuilt folder (linux-x86_64 on Linux CI)
HOST_TAG="linux-x86_64"
if [ ! -d "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG" ]; then
  HOST_TAG="$(ls -1 "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt" | head -n 1)"
fi
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG/bin"
mkdir -p "$WORK/pkgconfig"

# Parse TARGET_ARCH_FLAGS into Meson array items
ARCH_MESON_ARGS=""
for flag in $TARGET_ARCH_FLAGS; do
  ARCH_MESON_ARGS+=", '$flag'"
done

echo "==> Generating Meson cross-file (API $ANDROID_API, toolchain: $HOST_TAG)"
cat > "$WORK/android-aarch64.txt" <<EOF
[binaries]
ar = '$TOOLCHAIN/llvm-ar'
c = ['ccache', '$TOOLCHAIN/aarch64-linux-android${ANDROID_API}-clang'${ARCH_MESON_ARGS}, '-D__ANDROID__']
cpp = ['ccache', '$TOOLCHAIN/aarch64-linux-android${ANDROID_API}-clang++'${ARCH_MESON_ARGS}, '-D__ANDROID__', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '-static-libstdc++']
c_ld = 'lld'
cpp_ld = 'lld'
strip = '$TOOLCHAIN/llvm-strip'
pkg-config = ['env', 'PKG_CONFIG_LIBDIR=$WORK/pkgconfig', '/usr/bin/pkg-config']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
EOF

configure_and_compile() {
  local lto_mode="$1"
  local lto_args=(-Db_lto=false)
  if [ "$lto_mode" = "thin" ]; then
    lto_args=(-Db_lto=true -Db_lto_mode=thin -Dallow-broken-lto=true)
  fi

  rm -rf "$WORK/build"
  echo "==> Configuring Mesa $MESA_VER ($MESA_SHA) [LTO=$lto_mode]"
  meson setup "$WORK/build" \
    --cross-file "$WORK/android-aarch64.txt" \
    -Dbuildtype=release \
    "${lto_args[@]}" \
    -Dstrip=true \
    -Dplatforms=android \
    -Dplatform-sdk-version="$PLATFORM_SDK_VERSION" \
    -Dandroid-stub=true \
    -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers= \
    -Dvulkan-drivers=freedreno \
    -Dfreedreno-kmds=kgsl \
    -Dvulkan-beta=true \
    -Dvideo-codecs= \
    -Degl=disabled \
    -Dglx=disabled \
    -Dgbm=disabled \
    -Dllvm=disabled \
    -Dvalgrind=disabled \
    -Dlibunwind=disabled \
    -Dzstd=disabled \
    -Dwerror=false \
    -Dc_args=-w \
    -Dcpp_args=-w 2>&1 | tee "$WORK/meson-$lto_mode.log"
  [ "${PIPESTATUS[0]}" -eq 0 ] || return 1

  echo "==> Compiling libvulkan_freedreno.so [LTO=$lto_mode]"
  ninja -C "$WORK/build" src/freedreno/vulkan/libvulkan_freedreno.so 2>&1 | tee "$WORK/ninja-$lto_mode.log"
  [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
}

print_build_errors() {
  echo
  echo "==================== BUILD ERRORS ($1) ===================="
  grep -n -B3 -A8 -e "error:" -e "ERROR:" "$WORK/ninja-$1.log" "$WORK/meson-$1.log" 2>/dev/null | head -n 160 || true
  echo "==========================================================="
}

LTO_USED="off"
if [ "${LTO:-thin}" = "thin" ]; then
  if configure_and_compile thin; then
    LTO_USED="thin"
  else
    print_build_errors thin
    echo "WARN: ThinLTO failed; retrying standard release build without LTO..."
  fi
fi

if [ "$LTO_USED" = "off" ]; then
  if ! configure_and_compile off; then
    print_build_errors off
    exit 1
  fi
fi

package_adrenotools_zip() {
  local variant_slug="$1"
  local display_name="$2"
  local description="$3"
  local pkg_dir="$WORK/pkg-${variant_slug}"
  local lib_name="vulkan.ad07xx.so"
  local zip_path="$OUT/${DRIVER_BASE_NAME}-${variant_slug}-${MESA_VER}-${MESA_SHA}.zip"

  rm -rf "$pkg_dir"
  mkdir -p "$pkg_dir"

  cp "$WORK/build/src/freedreno/vulkan/libvulkan_freedreno.so" "$pkg_dir/$lib_name"
  "$TOOLCHAIN/llvm-strip" --strip-unneeded "$pkg_dir/$lib_name"
  patchelf --set-soname "$lib_name" "$pkg_dir/$lib_name"

  cat > "$pkg_dir/meta.json" <<EOF
{
  "schemaVersion": 1,
  "name": "$display_name",
  "description": "$description",
  "author": "b0urbonn",
  "packageVersion": "2",
  "vendor": "Mesa",
  "driverVersion": "Mesa $MESA_VER ($MESA_SHA)",
  "minApi": $MIN_API_META,
  "libraryName": "$lib_name"
}
EOF

  (
    cd "$pkg_dir"
    zip -9 "$zip_path" "$lib_name" meta.json
  )
  echo "==> Packaged: $zip_path ($(du -h "$zip_path" | cut -f1))"
}

# 1. Package primary HyperOS 2 tuned Poco F6 Pro v2 driver (enable_tp_ubwc_flag_hint = True)
package_adrenotools_zip \
  "v2-HyperOS2-12GB" \
  "Turnip v2 A740 Poco F6 Pro (GTA V HyperOS 2)" \
  "v2 for Poco F6 Pro (12GB / HyperOS 2): UBWC fix, ThinLTO ($LTO_USED), 4-thread parallel shader compile, KGSL hi-prio + fence cache, 35% UMA cap & IOCOHERENT"

# 2. Build & package fallback variant for older v6xx vendor GPU blobs (enable_tp_ubwc_flag_hint = False)
echo "==> Building incremental LegacyBlob variant (enable_tp_ubwc_flag_hint=False for older v6xx ROMs)"
python3 -c '
p = "src/freedreno/common/freedreno_devices.py"
s = open(p).read()
t = "[a7xx_base, a7xx_gen2, GPUProps(enable_tp_ubwc_flag_hint = True)]"
assert t in s, "Expected FD740 UBWC override not found"
idx = s.index("name=\"FD740\"")
pos = s.index(t, idx)
s = s[:pos] + "[a7xx_base, a7xx_gen2]" + s[pos+len(t):]
open(p, "w").write(s)
'
ninja -C "$WORK/build" src/freedreno/vulkan/libvulkan_freedreno.so

package_adrenotools_zip \
  "v2-LegacyBlob-12GB" \
  "Turnip v2 A740 Poco F6 Pro (GTA V Legacy v6xx)" \
  "v2 for Poco F6 Pro (12GB) on older MIUI/HyperOS 1 v6xx vendor firmware (UBWC hint off, LTO: $LTO_USED)"

# 3. Package companion Magisk / KernelSU / APatch Root Booster module (for rooted Poco F6 Pro HyperOS 2)
if [ -d "$ROOT/magisk-booster" ]; then
  echo "==> Packaging Magisk / KernelSU companion root booster module"
  MOD_STAGE="$WORK/magisk-booster-stage"
  MOD_ZIP="$OUT/PocoF6Pro-GTAV-HyperOS2-12GB-RootBooster-Magisk-KSU.zip"
  rm -rf "$MOD_STAGE"
  cp -R "$ROOT/magisk-booster" "$MOD_STAGE"
  if [ -f "$ROOT/dxvk.conf" ]; then
    cp "$ROOT/dxvk.conf" "$MOD_STAGE/dxvk.conf"
  fi
  (
    cd "$MOD_STAGE"
    zip -9 -r "$MOD_ZIP" . -x "*.DS_Store"
  )
  echo "==> Packaged: $MOD_ZIP ($(du -h "$MOD_ZIP" | cut -f1))"
fi

# Copy recommended dxvk.conf alongside driver zips for convenience
if [ -f "$ROOT/dxvk.conf" ]; then
  cp "$ROOT/dxvk.conf" "$OUT/dxvk.conf"
fi

echo "v2-$MESA_VER-$MESA_SHA" > "$OUT/build_version.txt"
echo "==> All packages built successfully in $OUT:"
ls -lh "$OUT"
