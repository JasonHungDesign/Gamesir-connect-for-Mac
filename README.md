# GameSir Connect for macOS

简体中文 · [English](README.en.md)

## 素材资产声明

本项目是独立维护的非官方 macOS 项目。项目及其安装包使用的 GameSir 品牌标识、应用图标、手柄图像和本地化文案，除另行说明的生成示意图外，取自 Windows 版 GameSir Connect 应用包。相关商标、版权及其他权利归 GameSir 或相应权利人所有。使用这些素材不代表 GameSir 对本项目的授权或背书。

GameSir 保留对其品牌及素材使用事项的最终解释权，并可要求本项目移除相关素材。GameSir 或其他相关权利人如对素材使用有异议，可联系本仓库维护者。收到权利人的移除请求后，维护者将及时移除相关素材，并下架本项目控制范围内包含该素材的安装包。

## 下载与更新记录

当前正式版为 **v1.0.3**，适用于 Apple 芯片 Mac。

[下载最新版与查看更新说明](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases/latest) · [查看历史版本](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases) · [仓库内的 v1.0.3 更新说明](releases/v1.0.3.md)

[下载 v1.0.4 Beta 1 测试版](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/releases/tag/v1.0.4-beta.1) · 启明星 2 USB 有线 Xbox 模式实验性适配，尚待真机验证。

[下载手柄适配助手 1.2.0（DMG）](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/raw/main/releases/PadLearner-1.2.0-arm64.dmg) · [提交手柄适配资料](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new?template=padlearner.md)

## 手柄支持列表

我目前只有超新星可供实机测试，启明星 2 的实验性功能仍需实机复测。

| 手柄 | 支持状态 |
| --- | --- |
| GameSir 超新星（Super Nova） | 支持 USB 有线连接（Xbox 模式），配置读取与按键映射改写已完成实机验证 |
| 启明星 2（Nova 2 Lite，`3537:100F`） | USB 实验性单键映射，含正面、正面斜视和背面。选择 LT、RT 自动切到斜视，L4、R4 切到背面。按键测试通过 USB FF7A 请求并解析实时输入，含摇杆、扳机和背键，待实机复测。按键测试仅开放 USB 有线 Xbox 模式 |
| Windows 设备表中的其他型号（源码预接入） | 已关联型号、协议分类和正面素材；配置读写尚未完成，不作为已支持型号 |
| 其他未登记型号 | 不支持 |

请通过 USB 数据线连接手柄，并按对应型号说明书的要求切换到 **Xbox 模式**。有线 Xbox 模式下超新星的设备身份为 `3537:100E`，带厂商配置通道，App 可以直接读取和改写机内配置。具体切换操作以该型号说明书为准。当前配置功能仅超新星完成实机验证。

### 实验性手柄适配

启明星 2 在 USB 有线 Xbox 模式下提供实验性摇杆、扳机和左右握把震动设置。进入页面会读取手柄参数，只有成功读取的项目可以编辑。点击「应用设置」前请记下原值，应用后检查回读结果。若提示部分写入，请重新读取并分别核对左右侧。扳机曲线取决于固件回包，配置保留情况待实机验证。

两款启明星均待实机验证。通过 USB 连接后进入「按键」，选择源键，等待读取成功，再选择目标并应用。写入前会核对原值，写入后会回读。请在「按键测试」验证输出，重新插拔后检查是否保留。仅支持单键映射，不覆盖已有组合键。启明星手柄图为参考产品外观生成的示意图。其余型号的素材登记不代表可写入。

新增型号的方法、当前进度和待验证项目见 [手柄适配开发说明](CONTROLLER_ADAPTERS.md)。

### 重新编译或升级后重新授权输入监控

当前构建使用临时签名。每次重新编译 App 或通过 DMG 升级后，请重新授予输入监控权限，App 才能连接手柄。

1. 退出旧版 GameSir Connect。在替换 App 前，打开「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 GameSir Connect 条目，点击「−」移除整条授权记录。
2. 用重新编译或从新版 DMG 取出的 App 替换旧版，然后打开新版 GameSir Connect。
3. 出现授权提示后，按提示为新版 App 添加并启用「输入监控」权限。授权后，App 就能识别已通过 USB 连接、处于 Xbox 模式的超新星手柄。

## 帮助补全手柄支持列表

[下载手柄适配助手 1.2.0（DMG）](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/raw/main/releases/PadLearner-1.2.0-arm64.dmg) · [提交手柄适配资料](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new?template=padlearner.md)

### 用独立助手登记按键

适用于 Apple 芯片 Mac，需 macOS 13 或更高版本。助手使用临时签名，未经公证。

1. 只连接一只手柄，使用 USB 有线 Xbox 模式。打开助手并授予「输入监控」权限。
2. 跟随提示登记按键、扳机和摇杆，跳过没有的按键，点击「导出 JSON」。采集过程无需修改手柄配置。
3. 检查原始输入和备注，移除个人信息。点击上方「提交手柄适配资料」，填写型号、固件版本（如已知）、连接模式和异常现象，拖入 JSON 或 ZIP 后提交。**Issue 和附件会公开。**

**插拔识别** 未知型号无需提前登记 HID。先尝试普通扫描。若找不到手柄或没有输入，点击「插拔识别」，拔下手柄后确认，再只插入目标手柄，等待几秒后点击「检测新手柄」。核对或手动填写手柄型号，再填写连接模式。此模式只读新增的 USB 手柄及厂商接口，不发送配置命令。若仍无输入，请直接导出 JSON，注明没有帧数变化。

[手柄适配助手](tools/PadLearner/README.md)可识别 7 个型号的 17 组 USB 有线身份，登记按键、摇杆和扳机，导出 HID 接口信息与输入 JSON。仅超新星、启明星 1 和启明星 2 的匹配接口提供配置入口，两款启明星均待真机验证。每种连接模式请单独保存，分享前检查原始样本。

### 只导出接口信息

欢迎使用其他型号 GameSir 手柄的用户下载带有「导出适配资料」功能的 App，提交设备信息，帮助我们补全手柄支持列表。导出工具集成在 App 的诊断窗口中。

1. 下载并安装包含导出工具的版本，按照手柄说明书切换到 Xbox 模式，通过 USB 数据线连接。
2. 打开诊断窗口，选择「导出适配资料」，再选择对应的 GameSir HID 接口并保存 JSON 文件。一个手柄可能有多个接口，请分别导出。
3. 检查文件并补充手柄型号、固件版本、连接模式和希望适配的功能。
4. 在本仓库[新建 Issue](https://github.com/JasonHungDesign/Gamesir-connect-for-Mac/issues/new)，附上导出的 JSON 文件和补充说明。

导出文件包含 VID/PID、报告描述符、报告长度和连接方式。工具仅读取接口描述信息，文件中不包含设备序列号、MAC 地址或实时输入记录。即使该型号尚未支持配置，也可以尝试导出接口信息。维护者会根据资料分析协议，后续仍需要持有对应手柄的用户协助实机验证。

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

1. **识别设备。** 记录完整型号、固件版本、连接方式和模式、USB VID/PID、HID usage page、报告 ID 和长度。先用只读查询确认接口和协议，再验证写入。蓝牙和 USB 分别记录。
2. **接入功能。** 在 [HID.swift](SwiftUI/Sources/HID.swift) 和 [Protocol.swift](SwiftUI/Sources/Protocol.swift) 中定位设备识别和协议实现，在 [AppModel.swift](SwiftUI/Sources/AppModel.swift) 中接入读写状态。先确认连接和读回，再逐项启用已验证的设置。写入后读回比对，声称可保存到手柄的设置还需验证断开重连后的结果。
3. **接入界面。** 复用现有手柄视图和按键测试页，核对图片热区、选中高亮与真实按键的对应关系。提交的设备支持范围以实机验证过的功能和连接方式为准。

对于使用同一 SAPJoy 配置协议的型号，在 [SAPJoyHardwareProfile](SwiftUI/Sources/SAPJoyPanels.swift) 中登记握手返回的设备 ID、显示名称、素材目录和已验证的功能。素材目录放在 `SwiftUI/Resources/型号Art/`，其中包含 `parts.json`。构建脚本会打包这类目录，连接后由已确认的型号选择素材和状态栏名称。VID/PID 用于筛选 HID 接口，共用同一 VID/PID 的型号需通过设备信息回包区分。使用不同协议的型号还需要独立验证并接入其配置通道。

### 合并请求需要附什么

| 项目 | 提交内容 |
| --- | --- |
| 设备与功能 | 型号、固件、macOS 版本、已测试的连接模式和功能，列出未验证的功能 |
| 协议改动 | VID/PID、HID 接口、报告格式和字段说明，附去除设备序列号等个人信息的诊断输出 |
| 实机验证 | 测试步骤和结果。涉及设备写入时，附写入前后的读回结果。涉及持久保存时，附断开重连结果 |
| 美术素材 | 带透明背景的手柄正面、背面 PNG。新增视图用到斜视或顶部时，也提交对应的 PNG。附新界面截图供核对 |
| 热区与高亮 | 提交与底图坐标一一对应的部件和 `parts.json`，注明画布尺寸、按键 ID、位置和形状。高亮图层和灯带蒙版按该型号实际使用情况提交。可参考 [超新星的现有素材](SwiftUI/Resources/SuperNovaArt) |
| 素材来源 | 对新增素材注明来源及再分发许可。自行制作的素材说明作者，使用第三方素材时附对应的授权依据 |

## 预登记设备身份

App 内置从当前分析的 Windows GameSir Connect 应用包设备表提取的 49 条配置模式记录，涵盖 38 组 VID/PID，保存于 `SwiftUI/Resources/controller-identities.json`。记录包含型号、VID/PID、HID usage page、连接模式和设备类型 ID。资源同时记录来源文件的 SHA-256。

未适配型号被枚举到后会显示「已检测 · 待适配」，中间显示导出资料的邀请和入口。导出文件附带候选型号，便于提交 Issue。配置功能仍按已验证的协议和设备握手启用。

配色或型号可能共用同一个 VID/PID，App 在确认型号前显示候选名称。Windows 包中仅提供固件更新信息、没有配置接口编号的条目未补造编号。通用 Xbox/DS4 身份无法单独确认手柄型号。上述记录代表当前分析包中的接口表，后续可随 Windows 版本更新。
