#!/bin/sh
# westonwrap.sh 会先 source control.txt，get_controls 会重置 SDL_GAMECONTROLLERCONFIG。
# Godot 4.5+ 使用 SDL3，而 muOS 的 gamecontrollerdb 条目按 SDL2 按键序号写（多出音量键），
# 因此只在检测到 muOS 的 muOS-Input-Source 输入设备时，按 SDL3 实际序号覆盖映射。
if grep -qs '^muOS-Input-Source$' /sys/class/input/event*/device/name; then
  export SDL_GAMECONTROLLERCONFIG="060000006d750000060700006f730000,muOS-Keys,a:b0,b:b1,x:b2,y:b3,leftshoulder:b4,rightshoulder:b5,lefttrigger:b6,righttrigger:b7,back:b8,start:b9,guide:b10,leftstick:b11,rightstick:b12,dpup:h0.1,dpleft:h0.8,dpright:h0.2,dpdown:h0.4,leftx:a0,lefty:a1,rightx:a2,righty:a3,platform:Linux,"
  unset SDL_GAMECONTROLLERCONFIG_FILE
fi
exec "$@"
