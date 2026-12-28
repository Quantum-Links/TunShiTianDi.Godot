# iOS 未签名构建

项目使用纯 2D 与 GL Compatibility 渲染器。iOS 构建需要 macOS、Xcode、Godot 4.8 标准版以及 Godot 4.8 的 iOS 导出模板。最低部署版本由 Godot 模板决定，当前为 iOS 15.0，仅构建真机 `arm64`。

## 触屏与设置

iOS 与 Android 共用同一套触控实现：左下方向盘、A 确认、B 菜单/返回；设置中可选择虚拟按键的「自动」「开启」「关闭」、十字键或滑动移动，以及交换 A、B 的位置。进入游戏后按 B 打开行军菜单，最后一项是「设置」。iOS 会使用系统安全区并支持横屏双向旋转。

键盘和手柄按键、摇杆方向在「设置 → 按键映射」中修改。iOS 手柄由 Godot 引擎通过系统手柄框架接入，蓝牙手柄需先在 iOS 系统设置中完成配对。

## 导出未签名 IPA

在仓库根目录运行：

```bash
./tools/export_ios_unsigned.sh
```

- 脚本会重新导入资源，调用 Godot 的「iOS」预设生成 Xcode 工程，再以 `CODE_SIGNING_ALLOWED=NO` 编译 Release 配置，最后打包为 `build/ios/TunShiTianDi-<版本号>-unsigned.ipa` 并生成同名 `.sha256` 文件。
- 可用 `GODOT=/path/to/Godot` 指定 Godot 可执行文件；默认查找 `godot` 命令和 `/Applications/Godot.app`。
- 「iOS」预设中的 `application/export_project_only=true`，因此 Godot 只生成 Xcode 工程，不直接产出 IPA。`application/app_store_team_id` 当前为占位值；Godot 要求该项非空，真正签名发布时请改用自己的 Team ID。

导出的 IPA 未签名，不能直接安装到设备或上传 App Store。需要在 Xcode 中配置自己的开发者证书和描述文件，或使用其他重签工具签名后再安装。

## 已知问题

Godot 4.8 官方 iOS 导出模板的模拟器切片不一致：`libgodot` 的模拟器库只有 `x86_64`，`AccessKit` 的模拟器库只有 `arm64`，因此模拟器构建会在链接阶段失败。真机 `arm64` 工程不受影响；脚本只验证真机构建。

Godot 4.8 首次重新导入资源时，可能更新部分 `.import` 文件中的默认导入参数；这些改动与 iOS 适配无关，提交前可按需还原。
