#!/usr/bin/env python3
"""Apply branch-resilient Poco F6 Pro (Adreno 740 / HyperOS 2 / 12GB) + Project Fuzzy GTA V tunings to Mesa."""
import pathlib
import sys


def patch_freedreno_devices(mesa_root: pathlib.Path) -> None:
    p = mesa_root / "src/freedreno/common/freedreno_devices.py"
    src = p.read_text()
    marker = 'name="FD740"'
    assert marker in src, "FD740 entry not found in freedreno_devices.py"
    idx = src.index(marker)
    target = "[a7xx_base, a7xx_gen2],"
    pos = src.index(target, idx)
    assert pos - idx < 400, "Unexpected distance to FD740 GPUProps list"
    replacement = "[a7xx_base, a7xx_gen2, GPUProps(enable_tp_ubwc_flag_hint = True)],"
    p.write_text(src[:pos] + replacement + src[pos + len(target):])
    print("   + patched FD740 enable_tp_ubwc_flag_hint = True")


def patch_turnip_drirc(mesa_root: pathlib.Path) -> None:
    p = mesa_root / "src/freedreno/vulkan/00-turnip-defaults.conf"
    src = p.read_text()

    # 1. Broaden DXVK indirect UBO allowance across all DXVK versions
    old_dxvk = '<engine engine_name_match="DXVK" engine_versions="0:8400896">'
    if old_dxvk in src:
        src = src.replace(old_dxvk, '<engine engine_name_match="DXVK">', 1)

    # 2. Add unconditional default profile for this dedicated Poco F6 Pro GTA V driver package
    #    so native ARM64 RAGE ports (com.thegwchr.fuzzy) receive every optimization even when
    #    VkApplicationInfo omits pEngineName="DXVK" or uses a non-EXE pApplicationName.
    default_block = """        <application name="Poco F6 Pro Project Fuzzy GTA V Default">
            <!-- Unconditional profile for this dedicated Poco F6 Pro GTA V Turnip package:
                 - Promotes uncached host-visible memory to Adreno 740 hardware IOCOHERENT WRITEBACK cache
                 - Enables D3D11 round-to-nearest-even texcoords, OOB UBO safety & fast D24S8 shadow border color
                 - Enables A740 concurrent binning while preferring SYSMEM on heavy deferred MRT passes
                 - Sets a safe 48% (~5.5 GB on 12 GB RAM) hard Vulkan heap ceiling to prevent Android 15 LMK kills
                   without premature VK_ERROR_OUT_OF_DEVICE_MEMORY during full-map streaming
            -->
            <option name="tu_override_uncached_as_cache_coherent" value="true" />
            <option name="tu_allow_oob_indirect_ubo_loads" value="true" />
            <option name="tu_enable_fast_border_color_for_undefined_formats" value="true" />
            <option name="tu_use_tex_coord_round_nearest_even_mode" value="true" />
            <option name="tu_allow_concurrent_binning" value="true" />
            <option name="tu_autotune_algorithm" value="prefer_sysmem" />
            <option name="heap_memory_percent" value="0.48" />
        </application>
    </device>"""
    assert "</device>" in src, "</device> closing tag not found in 00-turnip-defaults.conf"
    src = src.replace("    </device>", default_block, 1)
    p.write_text(src)
    print("   + patched 00-turnip-defaults.conf (unconditional Fuzzy GTA V + 48% 12GB UMA ceiling)")


def patch_tu_device(mesa_root: pathlib.Path) -> None:
    p = mesa_root / "src/freedreno/vulkan/tu_device.cc"
    src = p.read_text()

    old_vsc = (
        "      device->vsc_draw_strm_pitch = 0x1000 + VSC_PAD;\n"
        "      device->vsc_prim_strm_pitch = 0x4000 + VSC_PAD;"
    )
    new_vsc = (
        "      device->vsc_draw_strm_pitch = 0x2000  + VSC_PAD;\n"
        "      device->vsc_prim_strm_pitch = 0x10000 + VSC_PAD;"
    )
    assert old_vsc in src, "VSC initial stream pitch block not found in tu_device.cc"
    src = src.replace(old_vsc, new_vsc, 1)

    old_sub = "&device->pipeline_suballoc, device, 128 * 1024,"
    new_sub = "&device->pipeline_suballoc, device, 512 * 1024,"
    assert old_sub in src, "pipeline_suballoc 128 KiB init not found in tu_device.cc"
    src = src.replace(old_sub, new_sub, 1)

    p.write_text(src)
    print("   + patched tu_device.cc (512 KiB pipeline_suballoc + VSC warmup)")


def main() -> None:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_freedreno_devices(root)
    patch_turnip_drirc(root)
    patch_tu_device(root)


if __name__ == "__main__":
    main()
