#!/usr/bin/env bash
# Orange Pi Zero 3 CPU 跑分脚本（需 sudo）
# 用法: sudo bash cpu-benchmark.sh [输出文件] [最高频率Hz，例如 1800000]
set -euo pipefail

P=/sys/devices/system/cpu/cpufreq/policy0
OUT="${1:-/tmp/cpu-benchmark-$(date +%Y%m%d-%H%M%S).txt}"
MAX_FREQ="${2:-}"

if [[ ! -d "$P" ]]; then
    echo "未找到 $P，请确认 cpufreq 驱动已加载" >&2
    exit 1
fi

OLD_GOV="$(cat "$P/scaling_governor")"
restore() {
    [[ -n "${OLD_GOV:-}" ]] && echo "$OLD_GOV" > "$P/scaling_governor" 2>/dev/null || true
}
trap restore EXIT

[[ -n "$MAX_FREQ" ]] && echo "$MAX_FREQ" > "$P/scaling_max_freq"
echo performance > "$P/scaling_governor"

vdd_cpu() {
    for d in /sys/class/regulator/regulator.*; do
        [[ "$(cat "$d/name" 2>/dev/null)" == "vdd-cpu" ]] && cat "$d/microvolts" && return
    done
    echo "unknown"
}
temp() { cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo "unknown"; }

{
    echo "===== $(date '+%F %T') ====="
    uname -a
    echo "debian_version=$(cat /etc/debian_version 2>/dev/null)"
    echo "governor=$(cat "$P/scaling_governor")"
    echo "max_freq=$(cat "$P/scaling_max_freq")"
    echo "available_frequencies=$(cat "$P/scaling_available_frequencies")"
    echo "cur_freq=$(cat "$P/scaling_cur_freq")"
    echo "vdd_cpu_uv=$(vdd_cpu)"
    echo "temp_before=$(temp)"

    echo; echo "===== sysbench CPU 1T ====="
    sysbench cpu --cpu-max-prime=20000 --threads=1 run

    echo; echo "===== sysbench CPU 4T ====="
    sysbench cpu --cpu-max-prime=20000 --threads=4 run

    echo; echo "===== 7-Zip mt1 ====="
    7z b -mmt1

    echo; echo "===== 7-Zip mt4 ====="
    7z b -mmt4

    echo; echo "===== OpenSSL SHA-256 ====="
    openssl speed -evp sha256

    echo; echo "===== OpenSSL AES-256-CBC ====="
    openssl speed -evp aes-256-cbc

    echo; echo "===== 结束 ====="
    echo "cur_freq=$(cat "$P/scaling_cur_freq")"
    echo "vdd_cpu_uv=$(vdd_cpu)"
    echo "temp_after=$(temp)"
} | tee "$OUT"

echo "结果已保存: $OUT"
