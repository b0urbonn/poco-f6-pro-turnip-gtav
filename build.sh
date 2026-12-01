#!/usr/bin/env bash
# Cross-compile v3 Mesa Turnip Vulkan drivers (Mesa 26.3.1 Stable + Mesa 27.0 Bleeding-Edge)
# and package the v3 Root Booster module for Poco F6 Pro (12GB / HyperOS 2.0.217.0) + Project Fuzzy GTA V.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=config.env
source "$ROOT/config.env"

STABLE_REF="${1:-$MESA_REF}"
BLEEDING_REF="${2:-main}"
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to your extracted Android NDK directory}"

WORK="$ROOT/work"
OUT="$ROOT/dist"
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"

HOST_TAG="linux-x86_64"
if [ ! -d "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG" ]; then
  HOST_TAG="$(ls -1 "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt" | head -n 1)"
fi
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG/bin"
mkdir -p "$WORK/pkgconfig"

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

build_mesa_variant() {
  local ref="$1"
  local slug="$2"
  local title_prefix="$3"
  local extra_desc="$4"
  local required="$5"

  local src_dir="$WORK/mesa-${slug}"
  local build_dir="$WORK/build-${slug}"

  echo ""
  echo "=================================================================="
  echo "==> Building Turnip v3 [$slug] from Mesa ref: $ref"
  echo "=================================================================="

  rm -rf "$src_dir" "$build_dir"
  if ! git clone --depth 1 --branch "$ref" "$MESA_REPO" "$src_dir" 2>/dev/null; then
    git clone "$MESA_REPO" "$src_dir"
    git -C "$src_dir" checkout "$ref"
  fi

  pushd "$src_dir" >/dev/null
  local mesa_sha mesa_ver
  mesa_sha="$(git rev-parse --short HEAD)"
  mesa_ver="$(tr -d '[:space:]' < VERSION)"
  git config user.name "turnip-builder"
  git config user.email "turnip-builder@localhost"

  echo "==> Applying branch-resilient Poco F6 Pro v3 tunings ($mesa_ver @ $mesa_sha)"
  if ! python3 "$ROOT/scripts/apply_v3_tunings.py" "$src_dir"; then
    popd >/dev/null
    [ "$required" = "true" ] && exit 1
    echo "WARN: Optional [$slug] tuning failed on upstream $ref; skipping."
    return 0
  fi
  git commit -am "apply v3 tunings" -q

  shopt -s nullglob
  for p in "$ROOT"/patches/*.patch "$ROOT"/patches/*.diff; do
    echo "   + $(basename "$p")"
    if ! git am --3way "$p" >/dev/null 2>&1; then
      git am --abort 2>/dev/null || true
      if ! git apply --3way --index "$p" >/dev/null 2>&1; then
        echo "WARN: Patch $(basename "$p") failed on $ref"
        popd >/dev/null
        [ "$required" = "true" ] && exit 1
        return 0
      fi
      git commit -qm "applied $(basename "$p")"
    fi
  done

  run_compile() {
    local lto_mode="$1"
    local lto_args=(-Db_lto=false)
    if [ "$lto_mode" = "thin" ]; then
      lto_args=(-Db_lto=true -Db_lto_mode=thin -Dallow-broken-lto=true)
    fi

    rm -rf "$build_dir"
    meson setup "$build_dir" \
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
      -Dcpp_args=-w 2>&1 | tee "$WORK/meson-${slug}-${lto_mode}.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || return 1

    ninja -C "$build_dir" src/freedreno/vulkan/libvulkan_freedreno.so 2>&1 | tee "$WORK/ninja-${slug}-${lto_mode}.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
  }

  local lto_used="off"
  if [ "${LTO:-thin}" = "thin" ] && run_compile thin; then
    lto_used="thin"
  elif run_compile off; then
    lto_used="off"
  else
    echo "ERROR: Compilation failed for [$slug] ($ref)"
    grep -n -B3 -A8 -e "error:" -e "ERROR:" "$WORK/ninja-${slug}-"*.log "$WORK/meson-${slug}-"*.log 2>/dev/null | head -n 120 || true
    popd >/dev/null
    [ "$required" = "true" ] && exit 1
    return 0
  fi
  popd >/dev/null

  local pkg_dir="$WORK/pkg-${slug}"
  local lib_name="vulkan.ad07xx.so"
  local zip_path="$OUT/${DRIVER_BASE_NAME}-v3-HyperOS2-${slug}-${mesa_ver}-${mesa_sha}.zip"
  mkdir -p "$pkg_dir"

  cp "$build_dir/src/freedreno/vulkan/libvulkan_freedreno.so" "$pkg_dir/$lib_name"
  "$TOOLCHAIN/llvm-strip" --strip-unneeded "$pkg_dir/$lib_name"
  patchelf --set-soname "$lib_name" "$pkg_dir/$lib_name"

  cat > "$pkg_dir/meta.json" <<EOF
{
  "schemaVersion": 1,
  "name": "$title_prefix ($mesa_ver)",
  "description": "$extra_desc | HyperOS 2 UBWC fix, unconditional Fuzzy GTA V driconf, 48% UMA cap, RB0 hi-prio + fence cache, 4-thread shaders (LTO: $lto_used)",
  "author": "b0urbonn",
  "packageVersion": "3",
  "vendor": "Mesa",
  "driverVersion": "Mesa $mesa_ver ($mesa_sha)",
  "minApi": $MIN_API_META,
  "libraryName": "$lib_name"
}
EOF

  (
    cd "$pkg_dir"
    zip -9 "$zip_path" "$lib_name" meta.json
  )
  echo "==> Packaged: $zip_path ($(du -h "$zip_path" | cut -f1))"

  if [ "$slug" = "Stable" ]; then
    echo "v3-${mesa_ver}-${mesa_sha}" > "$OUT/build_version.txt"
  fi
}

# 1. Build rock-solid Mesa 26.3.1 Stable v3 driver (required)
build_mesa_variant \
  "$STABLE_REF" \
  "Stable" \
  "Turnip v3 Poco F6 Pro Stable" \
  "Rock-solid Mesa stable release tuned for Poco F6 Pro 12GB + Project Fuzzy GTA V" \
  "true"

# 2. Build bleeding-edge Mesa 27.0 (main) v3 driver with upstream's newest A740 descriptor prefetch & resbase
if [ "$BLEEDING_REF" != "none" ] && [ "$BLEEDING_REF" != "$STABLE_REF" ]; then
  build_mesa_variant \
    "$BLEEDING_REF" \
    "Mesa27-Fast" \
    "Turnip v3 Poco F6 Pro Fast" \
    "Bleeding-edge Mesa 27.0 with A740 HW descriptor prefetch + has_resbase for Poco F6 Pro 12GB + Fuzzy GTA V" \
    "false"
fi

# 3. Package v3 companion Magisk / KernelSU / APatch Root Booster module
if [ -d "$ROOT/magisk-booster" ]; then
  echo "==> Packaging v3 Magisk / KernelSU companion root booster module"
  MOD_STAGE="$WORK/magisk-booster-stage"
  MOD_ZIP="$OUT/PocoF6Pro-GTAV-HyperOS2-12GB-RootBooster-v3-Magisk-KSU.zip"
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

if [ -f "$ROOT/dxvk.conf" ]; then
  cp "$ROOT/dxvk.conf" "$OUT/dxvk.conf"
fi

echo "==> All v3 packages built successfully in $OUT:"
ls -lh "$OUT"
