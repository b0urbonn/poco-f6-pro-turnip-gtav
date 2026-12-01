#!/system/bin/sh
# Poco F6 Pro (vermeer / SM8550-AB / Adreno 740 / 12GB) per-game booster for Project Fuzzy GTA V
MODDIR="${0%/*}"
STATE_DIR="/dev/pocof6pro_gtav_booster"
LOG_FILE="$STATE_DIR/booster.log"
TARGET_PKG="com.thegwchr.fuzzy"

mkdir -p "$STATE_DIR"
log_msg() {
  echo "[$(date '+%H:%M:%S')] $1" >> "$LOG_FILE"
  # Keep log small
  if [ "$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)" -gt 120 ]; then
    tail -n 80 "$LOG_FILE" > "$LOG_FILE.tmp" && mv "$LOG_FILE.tmp" "$LOG_FILE"
  fi
}

# Wait for Android 15 / HyperOS 2 boot completion
while [ "$(getprop sys.boot_completed)" != "1" ]; do
  sleep 3
done
sleep 12

log_msg "Boot completed; applying safe 12GB LPDDR5X VM & Android 15 phantom-process tweaks"

# 1. Disable Android 14/15 Phantom Process Killer so translated GTA V / Wine / Box64 child threads never get killed
cmd device_config set_sync_disabled_for_tests persistent >/dev/null 2>&1
cmd device_config put activity_manager max_phantom_processes 2147483647 >/dev/null 2>&1
settings put global settings_enable_monitor_phantom_procs false >/dev/null 2>&1

# 2. Tune VM for fast in-RAM ZRAM on 12GB LPDDR5X (page-cluster=0 avoids multi-page swap latency stalls)
[ -w /proc/sys/vm/page-cluster ] && echo 0 > /proc/sys/vm/page-cluster 2>/dev/null
[ -w /proc/sys/vm/swappiness ] && echo 100 > /proc/sys/vm/swappiness 2>/dev/null
[ -w /proc/sys/vm/watermark_scale_factor ] && echo 10 > /proc/sys/vm/watermark_scale_factor 2>/dev/null

# Helper: pick a valid OPP frequency >= target from a space-separated sysfs list
pick_freq_ge() {
  target="$1"
  list_file="$2"
  [ -r "$list_file" ] || return 1
  chosen=""
  # Frequencies may be ascending or descending depending on node
  for f in $(tr ' ' '\n' < "$list_file" | sort -n); do
    [ -n "$f" ] || continue
    chosen="$f"
    if [ "$f" -ge "$target" ] 2>/dev/null; then
      echo "$f"
      return 0
    fi
  done
  [ -n "$chosen" ] && echo "$chosen"
}

save_node() {
  key="$1"
  node="$2"
  if [ -r "$node" ] && [ ! -f "$STATE_DIR/orig_$key" ]; then
    cat "$node" > "$STATE_DIR/orig_$key" 2>/dev/null
  fi
}

restore_node() {
  key="$1"
  node="$2"
  if [ -f "$STATE_DIR/orig_$key" ] && [ -w "$node" ]; then
    val="$(cat "$STATE_DIR/orig_$key" 2>/dev/null)"
    [ -n "$val" ] && echo "$val" > "$node" 2>/dev/null
    rm -f "$STATE_DIR/orig_$key"
  fi
}

deploy_dxvk_conf_if_missing() {
  [ -f "$MODDIR/dxvk.conf" ] || return 0
  APP_DATA="/data/media/0/Android/data/$TARGET_PKG/files"
  [ -d "$APP_DATA" ] || return 0

  OWNER_UID="$(stat -c '%u:%g' "$APP_DATA" 2>/dev/null)"
  for sub in "$APP_DATA" "$APP_DATA/game"; do
    if [ -d "$sub" ] && [ ! -f "$sub/dxvk.conf" ]; then
      cp "$MODDIR/dxvk.conf" "$sub/dxvk.conf" 2>/dev/null
      [ -n "$OWNER_UID" ] && chown "$OWNER_UID" "$sub/dxvk.conf" 2>/dev/null
      chmod 0660 "$sub/dxvk.conf" 2>/dev/null
      log_msg "Auto-deployed 12GB dxvk.conf to $sub/dxvk.conf"
    fi
  done
}

KGSL_DEVFREQ="/sys/class/kgsl/kgsl-3d0/devfreq"
THERMAL_SCONFIG="/sys/class/thermal/thermal_message/sconfig"
CPU_P4="/sys/devices/system/cpu/cpufreq/policy4"
CPU_P7="/sys/devices/system/cpu/cpufreq/policy7"

apply_gtav_boost() {
  deploy_dxvk_conf_if_missing

  # Save original HyperOS 2 values before touching anything
  save_node "sconfig" "$THERMAL_SCONFIG"
  save_node "gpu_min_freq" "$KGSL_DEVFREQ/min_freq"
  save_node "adrenoboost" "$KGSL_DEVFREQ/adrenoboost"
  save_node "cpu_p4_min" "$CPU_P4/scaling_min_freq"
  save_node "cpu_p7_min" "$CPU_P7/scaling_min_freq"

  # Reclaim clean pagecache once at GTA V startup to maximize free 12GB RAM
  sync
  [ -w /proc/sys/vm/drop_caches ] && echo 1 > /proc/sys/vm/drop_caches 2>/dev/null

  # Xiaomi native Evaluation/Game thermal profile (unlocks sustained TDP while keeping 120W HyperCharge & thermal safety)
  [ -w "$THERMAL_SCONFIG" ] && echo 10 > "$THERMAL_SCONFIG" 2>/dev/null

  # Raise Adreno 740 floor to ~400 MHz using an exact supported OPP to stop 220 MHz camera-pan stutters
  GPU_FLOOR="$(pick_freq_ge 400000000 "$KGSL_DEVFREQ/available_frequencies")"
  if [ -n "$GPU_FLOOR" ] && [ -w "$KGSL_DEVFREQ/min_freq" ]; then
    echo "$GPU_FLOOR" > "$KGSL_DEVFREQ/min_freq" 2>/dev/null
  fi
  [ -w "$KGSL_DEVFREQ/adrenoboost" ] && echo 1 > "$KGSL_DEVFREQ/adrenoboost" 2>/dev/null

  # Gently hold SM8550 A715/A710 (policy4) & Cortex-X3 (policy7) floors above deep-idle states during gameplay
  P4_FLOOR="$(pick_freq_ge 1200000 "$CPU_P4/scaling_available_frequencies")"
  [ -n "$P4_FLOOR" ] && [ -w "$CPU_P4/scaling_min_freq" ] && echo "$P4_FLOOR" > "$CPU_P4/scaling_min_freq" 2>/dev/null
  P7_FLOOR="$(pick_freq_ge 1400000 "$CPU_P7/scaling_available_frequencies")"
  [ -n "$P7_FLOOR" ] && [ -w "$CPU_P7/scaling_min_freq" ] && echo "$P7_FLOOR" > "$CPU_P7/scaling_min_freq" 2>/dev/null

  echo "ACTIVE" > "$STATE_DIR/mode"
  log_msg "GTA V detected -> Boost ACTIVE (sconfig=10, gpu_min=${GPU_FLOOR:-stock})"
}

refresh_active_boost() {
  PIDS="$1"
  # Keep sconfig=10 asserted in case Xiaomi joyose resets it on shade pulldown
  [ -w "$THERMAL_SCONFIG" ] && echo 10 > "$THERMAL_SCONFIG" 2>/dev/null
  # Protect Fuzzy / GTA V processes from Android 15 Low Memory Killer
  for pid in $PIDS; do
    [ -w "/proc/$pid/oom_score_adj" ] && echo -800 > "/proc/$pid/oom_score_adj" 2>/dev/null
  done
}

restore_stock_profile() {
  restore_node "sconfig" "$THERMAL_SCONFIG"
  restore_node "gpu_min_freq" "$KGSL_DEVFREQ/min_freq"
  restore_node "adrenoboost" "$KGSL_DEVFREQ/adrenoboost"
  restore_node "cpu_p4_min" "$CPU_P4/scaling_min_freq"
  restore_node "cpu_p7_min" "$CPU_P7/scaling_min_freq"
  echo "IDLE" > "$STATE_DIR/mode"
  log_msg "GTA V exited -> Restored stock HyperOS 2 battery/thermal settings"
}

echo "IDLE" > "$STATE_DIR/mode"
BOOST_ACTIVE=0
TICK=0

while true; do
  PIDS="$(pidof "$TARGET_PKG" 2>/dev/null)"
  if [ -n "$PIDS" ]; then
    if [ "$BOOST_ACTIVE" -eq 0 ]; then
      apply_gtav_boost
      refresh_active_boost "$PIDS"
      BOOST_ACTIVE=1
      TICK=0
    else
      TICK=$((TICK + 1))
      if [ "$TICK" -ge 3 ]; then
        refresh_active_boost "$PIDS"
        TICK=0
      fi
    fi
  else
    if [ "$BOOST_ACTIVE" -eq 1 ]; then
      restore_stock_profile
      BOOST_ACTIVE=0
    fi
  fi
  sleep 5
done
