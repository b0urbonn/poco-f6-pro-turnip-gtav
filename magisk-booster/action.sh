#!/system/bin/sh
# Magisk / KernelSU / APatch "Action" button live diagnostics (v3)
STATE_DIR="/dev/pocof6pro_gtav_booster"
KGSL_DEVFREQ="/sys/class/kgsl/kgsl-3d0/devfreq"
THERMAL_SCONFIG="/sys/class/thermal/thermal_message/sconfig"

echo "=============================================="
echo " Poco F6 Pro GTA V Booster v3 — Live Status"
echo "=============================================="
echo "Mode           : $(cat "$STATE_DIR/mode" 2>/dev/null || echo 'Service starting...')"
echo "Fuzzy PID      : $(pidof com.thegwchr.fuzzy 2>/dev/null || echo 'Not running')"
echo "Thermal sconfig: $(cat "$THERMAL_SCONFIG" 2>/dev/null || echo 'N/A') (10 = Game Boost)"
echo "top-app CPUs   : $(cat /dev/cpuset/top-app/cpus 2>/dev/null || echo 'N/A') (0-7 unlocks Cortex-X3)"
echo "Adreno 740 Cur : $(cat "$KGSL_DEVFREQ/cur_freq" 2>/dev/null || echo 'N/A') Hz"
echo "Adreno 740 Min : $(cat "$KGSL_DEVFREQ/min_freq" 2>/dev/null || echo 'N/A') Hz"
echo ""
echo "--- SM8550 CPU Clusters ---"
for pol in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$pol" ] || continue
  pname="${pol##*/}"
  cur="$(cat "$pol/scaling_cur_freq" 2>/dev/null || echo '?')"
  min="$(cat "$pol/scaling_min_freq" 2>/dev/null || echo '?')"
  echo "$pname : cur=${cur} kHz | min=${min} kHz"
done
echo ""
echo "--- Memory (12 GB LPDDR5X + ZRAM) ---"
grep -E "MemTotal|MemAvailable|SwapTotal|SwapFree" /proc/meminfo 2>/dev/null
echo ""
DXVK_STATUS="Will auto-install on next Fuzzy launch"
for d in "/data/media/0/Android/data/com.thegwchr.fuzzy/files/game/dxvk.conf" \
         "/data/media/0/Android/data/com.thegwchr.fuzzy/files/dxvk.conf"; do
  if [ -f "$d" ]; then
    if grep -q "^# PocoF6Pro-Booster-v3" "$d" 2>/dev/null; then
      DXVK_STATUS="v3 installed ($d)"
    else
      DXVK_STATUS="Custom/older file present ($d)"
    fi
    break
  fi
done
echo "dxvk.conf      : $DXVK_STATUS"
echo ""
echo "--- Recent Booster Log ---"
tail -n 6 "$STATE_DIR/booster.log" 2>/dev/null || echo "(no events yet)"
echo "=============================================="
