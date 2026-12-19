#!/bin/sh
# 吞食天地2 HD2D — muOS / PortMaster 入口
# 放在 <SD根>/ROMS/Ports/TunShiTianDi.sh，游戏数据在 <SD根>/ports/tunshitiandi/
#
# H700 没有 /dev/dri 也没有 X，画面靠 PortMaster 的 WestonPack：
# 它检测到无 GBM/DRM 会伪造 /dev/dri/card0，用 headless weston + crusty 提供 X11，
# Godot 以 X11 客户端身份运行。engine+pck 打包在只读 squashfs 里，挂到 /tmp 使用。
set -u

SCRIPT=$(readlink -f "$0")
SDROOT=$(dirname "$(dirname "$(dirname "$SCRIPT")")")

GAMEDIR="${GAMEDIR:-}"
if [ -z "$GAMEDIR" ]; then
    for d in "$SDROOT/ports/tunshitiandi" "$SDROOT/Ports/tunshitiandi" \
             "$(dirname "$SCRIPT")/tunshitiandi"; do
        [ -f "$d/game.squashfs" ] && { GAMEDIR="$d"; break; }
    done
fi
[ -n "$GAMEDIR" ] && [ -f "$GAMEDIR/game.squashfs" ] || {
    echo "找不到 game.squashfs，请确认解压在 SD 卡根目录（ports/tunshitiandi/）" >&2
    sleep 5
    exit 1
}

# 存档写到游戏目录下的 conf/，跟着游戏走，不污染 squashfs。
export XDG_DATA_HOME="$GAMEDIR/conf"
export XDG_CONFIG_HOME="$GAMEDIR/conf"
mkdir -p "$XDG_DATA_HOME" 2>/dev/null

: "${XDG_RUNTIME_DIR:=/tmp/xdg-$(id -u)}"
export XDG_RUNTIME_DIR
[ -d "$XDG_RUNTIME_DIR" ] || { mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"; }

# Mali-G31 只有可靠的 GLES3 路径；音频走 ALSA。
AUDIO="${AUDIO_DRIVER:-ALSA}"
RES_W="${DISPLAY_WIDTH:-640}"
RES_H="${DISPLAY_HEIGHT:-480}"

MNT=/tmp/tsdt
mkdir -p "$MNT"
GAME_BIN="$MNT/TunShiTianDi.arm64"
GAME_PCK="$MNT/TunShiTianDi.pck"
# 注意：导出模板用 disable_path_overrides=yes 编译，--main-pack 会被直接拒绝。
# 引擎按「可执行文件同目录、同名的 .pck」自动找包，所以 squashfs 里必须是
# TunShiTianDi.arm64 + TunShiTianDi.pck 这个配对，别改名。

# 已经挂着就直接用（重复启动 / 从桌面重进的情况）
if [ ! -x "$GAME_BIN" ]; then
    mount -t squashfs -o loop,ro "$GAMEDIR/game.squashfs" "$MNT" 2>/dev/null ||
        mount "$GAMEDIR/game.squashfs" "$MNT" 2>/dev/null ||
        { echo "挂载 game.squashfs 失败" >&2; sleep 5; exit 1; }
    chmod +x "$GAME_BIN" 2>/dev/null
fi

# ---- 找显示服务 ----
if [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${DISPLAY:-}" ]; then
    cd "$MNT" && exec "./TunShiTianDi.arm64" \
        --rendering-driver opengl3_es --audio-driver "$AUDIO" --fullscreen
fi

WRAP=""
for b in /tmp/weston "$HOME/weston"; do
    [ -x "$b/westonwrap.sh" ] && { WRAP="$b/westonwrap.sh"; break; }
done

if [ -z "$WRAP" ]; then
    for cf in /mnt/mmc/MUOS/PortMaster /mnt/sdcard/MUOS/PortMaster "$HOME/MUOS/PortMaster"; do
        [ -d "$cf/libs" ] || continue
        # 实际文件名是 weston_pkg_0.2.squashfs，没有 .aarch64 中缀
        for sq in "$cf"/libs/weston_pkg*.squashfs; do
            [ -f "$sq" ] || continue
            mkdir -p /tmp/weston
            mount -t squashfs -o loop,ro "$sq" /tmp/weston 2>/dev/null ||
                mount "$sq" /tmp/weston 2>/dev/null ||
                echo "WestonPack 挂载失败：$sq" >&2
            [ -x /tmp/weston/westonwrap.sh ] && WRAP=/tmp/weston/westonwrap.sh
            break
        done
        [ -n "$WRAP" ] && break
    done
fi

if [ -n "$WRAP" ]; then
    # crusty_x11egl = crusty 提供 X11 + EGL(OpenGLES)，对应 Godot 的 opengl3_es
    export WESTON_HEADLESS_WIDTH="$RES_W" WESTON_HEADLESS_HEIGHT="$RES_H"
    cd "$MNT" || exit 1
    exec "$WRAP" headless noop kiosk crusty_x11egl \
        "$GAME_BIN" \
        --rendering-driver opengl3_es --audio-driver "$AUDIO" \
        --resolution "${RES_W}x${RES_H}" -f
fi

if [ -d /dev/dri ] && command -v cage >/dev/null 2>&1; then
    exec cage -s -- "$GAME_BIN" \
        --rendering-driver opengl3_es --audio-driver "$AUDIO" --fullscreen
fi

cat >&2 <<EOF
没有找到可用于显示的镜像。
  game.squashfs : 已挂在 $MNT
  westonwrap.sh : 未找到
  PortMaster    : $(ls -d /mnt/mmc/MUOS/PortMaster /mnt/sdcard/MUOS/PortMaster 2>/dev/null | head -1)
请用 PortMaster → Options → Runtime Manager 安装 WestonPack，
文件应位于 /mnt/mmc/MUOS/PortMaster/libs/weston_pkg_0.2.squashfs
EOF
sleep 8
exit 1
