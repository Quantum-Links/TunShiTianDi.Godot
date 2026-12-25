#!/bin/bash
# 吞食天地 HD-2D — 通用 PortMaster 入口，不绑定具体 CFW。
# 安装：由 PortMaster / Harbourmaster 安装 TunShiTianDi.zip；脚本落在当前固件的脚本目录，
# 数据目录为 <ports>/tunshitiandi/。runtime 依赖 WestonPack 0.2 已写在 port.json 的 attr.runtime。

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi
source "$controlfolder/control.txt"
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
get_controls

GAMEDIR=/$directory/ports/tunshitiandi
CONFDIR="$GAMEDIR/conf/"
$ESUDO mkdir -p "$CONFDIR"
cd "$GAMEDIR" || exit 1
> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

export XDG_DATA_HOME="$CONFDIR"
export XDG_CONFIG_HOME="$CONFDIR"

if [ "${DEVICE_ARCH}" != "aarch64" ]; then
  pm_message "TunShiTianDi 目前只提供 aarch64 版本"
  sleep 5
  exit 1
fi

GAME_BIN="$GAMEDIR/tunshitiandi.aarch64"
if [ ! -f "$GAME_BIN" ] || [ ! -f "$GAMEDIR/tunshitiandi.pck" ]; then
  pm_message "游戏文件不完整，请重新安装 TunShiTianDi.zip"
  sleep 5
  exit 1
fi
chmod +x "$GAME_BIN"

# WestonPack 0.2：port.json 已声明 runtime，PortMaster 安装时会自动拉取；
# 手动装 zip 或旧版 PortMaster 时再用 harbourmaster 补检查一次。
weston_runtime="weston_pkg_0.2"
weston_dir=/tmp/weston
$ESUDO mkdir -p "$weston_dir"
if [ ! -f "$controlfolder/libs/${weston_runtime}.squashfs" ]; then
  if [ ! -f "$controlfolder/harbourmaster" ]; then
    pm_message "这个移植包需要新版 PortMaster 和 WestonPack 0.2 运行库，请先更新 PortMaster。"
    sleep 5
    exit 1
  fi
  $ESUDO "$controlfolder/harbourmaster" --quiet --no-check runtime_check "${weston_runtime}.squashfs"
fi
if [ "${PM_CAN_MOUNT}" != "N" ]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi
$ESUDO mount "$controlfolder/libs/${weston_runtime}.squashfs" "$weston_dir" || {
  pm_message "挂载 WestonPack 运行库失败"
  sleep 5
  exit 1
}

# 游戏自己读手柄；gptokeyb2 只负责 SELECT+START 退出热键。
$GPTOKEYB2 "tunshitiandi.aarch64" &
pm_platform_helper "$GAME_BIN"

# muOS 的 mod_muOS.txt 会把 foreground_process 写成可执行文件 basename，而
# proc_die.sh 用 pgrep -f <basename> 会同时命中 westonwrap/gptokeyb2/watcher。
# 等游戏进程真正起来后改成它的 PID（proc_die 对纯数字直接 kill 该 PID），
# 退出时恢复前端进程名。
MUOS_FG=0
GAME_PID_WATCH=""
if command -v SET_VAR >/dev/null 2>&1; then
  MUOS_FG=1
  (
    i=0
    while [ "$i" -lt 150 ]; do
      pid=$(pgrep -f "^${GAME_BIN}( |$)" 2>/dev/null | head -n 1)
      if [ -n "$pid" ]; then
        SET_VAR system foreground_process "$pid" 2>/dev/null || true
        exit 0
      fi
      sleep 0.2
      i=$((i + 1))
    done
  ) &
  GAME_PID_WATCH=$!
fi

# muOS 物理手柄退出兜底：读 /dev/muinput/*-source 和 muOS-Keys，不依赖系统
# Force Quit，也不依赖游戏自己的退出菜单。
HK_PID=""
if [ -f "$GAMEDIR/exit_hotkey.py" ] && command -v python3 >/dev/null 2>&1 && \
   { [ -d /dev/muinput ] || [ -e /opt/muos/script/mux/proc_die.sh ]; }; then
  python3 "$GAMEDIR/exit_hotkey.py" "tunshitiandi.aarch64" >/dev/null 2>&1 &
  HK_PID=$!
fi

# run_game.sh 只在检测到 muOS 的 muOS-Input-Source 设备时修正 SDL3 按键序号映射，
# 其他固件保留 control.txt / get_controls 提供的 SDL_GAMECONTROLLERCONFIG。
$ESUDO env "$weston_dir/westonwrap.sh" headless noop kiosk crusty_x11egl \
  XDG_DATA_HOME="$CONFDIR" "$GAMEDIR/run_game.sh" "$GAME_BIN" \
  --resolution "${DISPLAY_WIDTH}x${DISPLAY_HEIGHT}" -f \
  --rendering-driver opengl3_es --audio-driver ALSA

if [ -n "$HK_PID" ]; then
  kill "$HK_PID" 2>/dev/null || true
  wait "$HK_PID" 2>/dev/null || true
fi
if [ -n "$GAME_PID_WATCH" ]; then
  kill "$GAME_PID_WATCH" 2>/dev/null || true
  wait "$GAME_PID_WATCH" 2>/dev/null || true
fi
if [ "$MUOS_FG" = 1 ]; then
  SET_VAR system foreground_process muxfrontend 2>/dev/null || true
fi

$ESUDO "$weston_dir/westonwrap.sh" cleanup 2>/dev/null || true
if [ "${PM_CAN_MOUNT}" != "N" ]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi
pm_finish
