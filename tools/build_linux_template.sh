#!/usr/bin/env bash
# 构建“基线 x86_64”导出模板并安装到 Godot 的模板目录。
#
# 为什么要自建：Godot 4.7.2 官方 linux_release.x86_64 里混入了 BMI2（shrx/shlx）、
# POPCNT、TZCNT、AES-NI 指令，在 Haswell 之前的 CPU（Sandy/Ivy Bridge、Core 2、
# 老赛扬和凌动）上会直接 SIGILL。本项目要求“普通 x86 CPU 能跑”，所以 x86_64
# 用 -march=x86-64 重新编译一份模板替换掉官方的。
#
#   ./tools/build_linux_template.sh                 # 克隆源码、编译、校验
#   ./tools/build_linux_template.sh --install       # 另外替换本机导出模板
#   GODOT_SRC=/path/to/godot ./tools/build_linux_template.sh
#
# 需要 gcc、scons>=4.5、pkg-config，以及 X11/Wayland/ALSA/PulseAudio/D-Bus/
# fontconfig/udev 的开发包。Ubuntu 上的完整依赖：
#   build-essential scons pkg-config libx11-dev libxcursor-dev libxrandr-dev
#   libxinerama-dev libxi-dev libgl1-mesa-dev libglu1-mesa-dev libasound2-dev
#   libpulse-dev libdbus-1-dev libudev-dev libfontconfig1-dev libfreetype6-dev
#   libwayland-dev libdecor-0-dev
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_VERSION="${GODOT_VERSION:-4.7.2}"
GODOT_SRC="${GODOT_SRC:-$ROOT/build/godot-src}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
INSTALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --install) INSTALL=1; shift ;;
        --src)
            [ $# -ge 2 ] || { echo "--src 需要一个目录参数" >&2; exit 2; }
            GODOT_SRC="$2"; shift 2 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
done

# 基线 x86-64（SSE2）所允许的指令集，显式关掉比 -march 更高的全部扩展。
BASELINE_FLAGS="-O3 -march=x86-64 -mtune=generic
    -mno-sse3 -mno-ssse3 -mno-sse4 -mno-sse4.1 -mno-sse4.2
    -mno-popcnt -mno-abm -mno-bmi -mno-bmi2
    -mno-aes -mno-pclmul -mno-avx -mno-avx2 -mno-avx512f
    -mno-fma -mno-f16c -mno-xop"

if [ ! -d "$GODOT_SRC/.git" ]; then
    echo "==> 克隆 Godot $GODOT_VERSION 源码到 $GODOT_SRC"
    mkdir -p "$(dirname "$GODOT_SRC")"
    git clone --depth 1 --branch "${GODOT_VERSION}-stable" \
        https://github.com/godotengine/godot.git "$GODOT_SRC"
fi

echo "==> 关闭 Godot 默认给 x86_64 加的 -msse4.2 -mpopcnt"
python3 - "$GODOT_SRC/SConstruct" <<'PY'
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
old = 'env.Append(CCFLAGS=["-msse4.2", "-mpopcnt"])'
new = 'env.Append(CCFLAGS=["-msse2"])  # 基线 x86-64，见 tools/BUILD_LINUX.md'
if old in src:
    open(path, "w", encoding="utf-8").write(src.replace(old, new))
    print("已改掉 SConstruct 里的 -msse4.2/-mpopcnt")
elif new in src:
    print("SConstruct 已是基线标志")
else:
    sys.exit("SConstruct 里找不到预期的 -msse4.2/-mpopcnt，请手动确认后重试")
PY

echo "==> 编译 template_release（x86_64 基线，-j$JOBS）"
( cd "$GODOT_SRC" && scons -j"$JOBS" platform=linuxbsd target=template_release arch=x86_64 \
    production=yes lto=none debug_symbols=no CCFLAGS="$BASELINE_FLAGS" )

TEMPLATE="$GODOT_SRC/bin/godot.linuxbsd.template_release.x86_64"
[ -f "$TEMPLATE" ] || { echo "模板未生成：$TEMPLATE" >&2; exit 1; }

echo "==> 校验模板指令集"
python3 "$ROOT/tools/check_linux_abi.py" "$TEMPLATE" --arch x86_64

if [ "$INSTALL" = 1 ]; then
    DEST="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${GODOT_VERSION}.stable"
    mkdir -p "$DEST"
    if [ -f "$DEST/linux_release.x86_64" ] && [ ! -f "$DEST/linux_release.x86_64.official" ]; then
        cp -p "$DEST/linux_release.x86_64" "$DEST/linux_release.x86_64.official"
    fi
    install -m 755 "$TEMPLATE" "$DEST/linux_release.x86_64"
    install -m 755 "$TEMPLATE" "$DEST/linux_debug.x86_64"
    echo "==> 已替换 $DEST/linux_release.x86_64（官方原文件备份为 .official）"
else
    echo "模板位于 $TEMPLATE；加 --install 可直接替换本机导出模板。"
fi