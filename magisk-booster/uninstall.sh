#!/system/bin/sh
# Restore default HyperOS thermal profile on module uninstall
[ -w /sys/class/thermal/thermal_message/sconfig ] && echo 0 > /sys/class/thermal/thermal_message/sconfig 2>/dev/null
rm -rf /dev/pocof6pro_gtav_booster 2>/dev/null
