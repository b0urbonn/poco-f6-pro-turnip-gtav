#!/system/bin/sh
# Magisk / KernelSU / APatch "Action" button status check
STATE_DIR="/dev/pocof6pro_gtav_booster"
KGSL_DEVFREQ="/sys/class/kgsl/kgsl-3d0/devfreq"
THERMAL_SCONFIG="/sys/class/thermal/thermal_message/sconfig"

echo "=========================================="
echo " Poco F6 Pro GTA V Booster — Live Status"
echo "=========================================="
echo "Mode          : $(cat "$STATE_DIR/mode" 2>/dev/null || echo 'Service starting...')"
echo "Fuzzy PID     : $(pidof com.thegwchr.fuzzy 2>/dev/null || echo 'Not running')"
echo "Thermal sconfig: $(cat "$THERMAL_SCONFIG" 2>/dev/null || echo 'N/A') (10 = Game Boost)"
echo "Adreno 740 Cur : $(cat "$KGSL_DEVFREQ/cur_freq" 2>/dev/null || echo 'N/A') Hz"
echo "Adreno 740 Min : $(cat "$KGSL_DEVFREQ/min_freq" 2>/dev/null || echo 'N/A') Hz"
echo ""
echo "--- Memory (12 GB LPDDR5X + ZRAM) ---"
grep -E "MemTotal|MemAvailable|SwapTotal|SwapFree" /proc/meminfo 2>/dev/null
echo ""
if [ -f "/data/media/0/Android/data/com.thegwchr.fuzzy/files/game/dxvk.conf" ] || \
   [ -f "/data/media/0/Android/data/com.thegwchr.fuzzy/files/dxvk.conf" ]; then
  echo "dxvk.conf     : Installed in com.thegwchr.fuzzy"
else
  echo "dxvk.conf     : Will auto-install on next Fuzzy launch"
fi
echo ""
echo "--- Recent Booster Log ---"
tail -n 6 "$STATE_DIR/booster.log" 2>/dev/null || echo "(no events yet)"
echo "=========================================="
