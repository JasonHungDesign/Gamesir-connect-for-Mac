# GameSir Connect for macOS

## 素材资产声明

本项目是独立维护的非官方 macOS 项目。项目及其安装包使用的 GameSir 品牌标识、应用图标、手柄图像和本地化文案，均取自 Windows 版 GameSir Connect 应用包。相关商标、版权及其他权利归 GameSir 或相应权利人所有。使用这些素材不代表 GameSir 对本项目的授权或背书。

GameSir 保留对其品牌及素材使用事项的最终解释权，并可要求本项目移除相关素材。GameSir 或其他相关权利人如对素材使用有异议，可联系本仓库维护者。收到权利人的移除请求后，维护者将及时移除相关素材，并下架本项目控制范围内包含该素材的安装包。

## 手柄支持列表

我目前只有超新星这一款手柄在使用，因此现版本只适配并在实机上测试了超新星。

| 手柄 | 支持状态 |
| --- | --- |
| GameSir 超新星（Super Nova） | 仅支持 USB 有线连接，手柄须处于 XInput（Xbox 手柄输入）模式 |
| 除超新星外的所有手柄 | 不支持 |

用 USB 数据线连接超新星，同时按住手柄上的「−」和「+」约 3 秒，循环切换模式。第 2 和第 4 个指示灯同时亮起时，手柄处于 XInput 模式。[GameSir 官方说明](https://gamesir.com/pages/faq-questions-about-super-nova)

### 重新编译或升级后重新授权输入监控

当前构建使用临时签名。每次重新编译 App 或通过 DMG 升级后，请重新授予输入监控权限，App 才能连接手柄。

1. 退出旧版 GameSir Connect。在替换 App 前，打开「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 GameSir Connect 条目，点击「−」移除整条授权记录。
2. 用重新编译或从新版 DMG 取出的 App 替换旧版，然后打开新版 GameSir Connect。
3. 出现授权提示后，按提示为新版 App 添加并启用「输入监控」权限。授权后，App 就能识别已通过 USB 连接、处于 XInput 模式的超新星手柄。

## 开发依赖

| 用途 | 依赖 |
| --- | --- |
| 运行或构建原生 App | Apple 芯片 Mac。当前构建目标为 arm64、macOS 13.0 |
| Swift 编译与资源打包 | 完整版 Xcode，安装在 `/Applications/Xcode.app` 或 `/Applications/Xcode-beta.app`。使用支持 macOS 26 API 的 SDK 编译，液态玻璃在 macOS 26 上启用 |
| 原生框架 | SwiftUI、AppKit、IOKit HID、GameController、CoreGraphics、Combine 和 Foundation，均随 Apple SDK 提供。原生 App 无第三方包依赖 |
| 可选的命令行诊断 | Python 3 和 `hidapi`（通过 `python3 -m pip install hidapi` 安装，建议在虚拟环境中安装）。原生 App 构建和运行无需 Python |

## 开发流程

1. Fork 仓库，克隆到本机，从 `main` 创建开发分支。
2. 在仓库根目录构建并运行。

   ```bash
   bash SwiftUI/build.sh
   open "SwiftUI/build/GameSir Connect.app"
   ```

3. 修改后运行以下命令。自检覆盖协议帧编解码和 HID 枚举，探测输出用于检查实际设备接口。

   ```bash
   bash SwiftUI/build.sh --selftest
   bash SwiftUI/build.sh --probe
   ```

4. 在实机上验证改动并向 `main` 提交 Pull Request。协议字段和已确认的设备行为记在 [PROTOCOL.md](PROTOCOL.md)。

## 适配其他手柄

1. **识别设备。** 记录完整型号、固件版本、连接方式和模式、USB VID/PID、HID usage page、报告 ID 和长度。先用只读查询确认接口和协议，再验证写入。蓝牙、接收器和 USB 分别记录。
2. **接入功能。** 在 [HID.swift](SwiftUI/Sources/HID.swift) 和 [Protocol.swift](SwiftUI/Sources/Protocol.swift) 中定位设备识别和协议实现，在 [AppModel.swift](SwiftUI/Sources/AppModel.swift) 中接入读写状态。先确认连接和读回，再逐项启用已验证的设置。写入后读回比对，声称可保存到手柄的设置还需验证断开重连后的结果。
3. **接入界面。** 复用现有手柄视图和按键测试页，核对图片热区、选中高亮与真实按键的对应关系。提交的设备支持范围以实机验证过的功能和连接方式为准。

### 合并请求需要附什么

| 项目 | 提交内容 |
| --- | --- |
| 设备与功能 | 型号、固件、macOS 版本、已测试的连接模式和功能，列出未验证的功能 |
| 协议改动 | VID/PID、HID 接口、报告格式和字段说明，附去除设备序列号等个人信息的诊断输出 |
| 实机验证 | 测试步骤和结果。涉及设备写入时，附写入前后的读回结果。涉及持久保存时，附断开重连结果 |
| 美术素材 | 带透明背景的手柄正面、背面 PNG。新增视图用到斜视或顶部时，也提交对应的 PNG。附新界面截图供核对 |
| 热区与高亮 | 提交与底图坐标一一对应的部件和 `parts.json`，注明画布尺寸、按键 ID、位置和形状。高亮图层和灯带蒙版按该型号实际使用情况提交。可参考 [超新星的现有素材](SwiftUI/Resources/SuperNovaArt) |
| 素材来源 | 对新增素材注明来源及再分发许可。自行制作的素材说明作者，使用第三方素材时附对应的授权依据 |
