# GameSir Connect for macOS

## 素材资产声明

本项目是独立维护的非官方 macOS 项目。项目及其安装包使用的 GameSir 品牌标识、应用图标、手柄图像和本地化文案，均取自 Windows 版 GameSir Connect 应用包。相关商标、版权及其他权利归 GameSir 或相应权利人所有。使用这些素材不代表 GameSir 对本项目的授权或背书。

GameSir 保留对其品牌及素材使用事项的最终解释权，并可要求本项目移除相关素材。GameSir 或其他相关权利人如对素材使用有异议，可联系本仓库维护者。收到权利人的移除请求后，维护者将及时移除相关素材，并下架本项目控制范围内包含该素材的安装包。

不需要驱动，不需要 Windows，不需要装 Connect。
有线插上就能读写手柄里存的配置。

## 起因

GameSir 没做 Mac 版配置软件。但 `GameSir Connect` 是 Electron 应用，
协议逻辑就在 `dist/electron/main.js` 里，是明文 JS。

当前实现的是从 Connect 提取的通用 C3 64 字节协议，记录在 [PROTOCOL.md](PROTOCOL.md)。
**这份 C3 命令表尚未证明适用于 T4N Pro。** T4N Pro / NovaPro 使用 SAPJoy 厂商 HID 路径；App 已接入公开 Super Nova 协议的机内映射读写流程，但有线 `3537:100E` 尚未完成真机验证。

## 原生应用

在项目根目录执行：

```bash
bash SwiftUI/build.sh
open "SwiftUI/build/GameSir Connect.app"
```

App 文件名和 Bundle ID 固定为 `GameSir Connect.app` 和
`com.hung.gamesir.t4npro.supernova`。更新通过 `SwiftUI/Info.plist` 的版本号区分。
使用 `bash SwiftUI/build.sh --install` 可安装到用户的「应用程序」文件夹。
更新后如果旧窗口还开着，退出 App 再打开同一路径即可。
应用图标使用 Windows 版 GameSir Connect 内嵌的原始图标，由构建脚本转为 macOS 图标。

Git 仓库以这里的 `gamesir-mac` 为准，包含 SwiftUI 源码和构建所需素材。
构建产物、第三方驱动安装包、虚拟环境及本机诊断文件由 `.gitignore` 排除。

## 语言与手柄图

- **语言**：照抄驱动设置面板的 Language 选择器，顶栏右侧地球按钮（显示当前代码，如 `ZH`）点开有 12 种语言：简体中文 / ENGLISH / Français / Deutsch / Español / Italiano / 日本語 / 한국인 / Português / Polski / Русский язык / العربية。**默认简体中文**，选择存 UserDefaults（`com.hung.gamesir.t4npro.supernova` 域，key `GameSirPad.language`）。
  文案来自 `SwiftUI/Resources/driver_l10n.json` —— 从驱动 `renderer.js` 的 12 份 i18n 字典（每份 404 项）原样提取，不自己编翻译；驱动字典没覆盖的少量界面词在 `Sources/L10n.swift` 的 `extras` 里补齐。切换后整棵视图树重建，所有面板即时刷新。
- **手柄图**：`static/devices/T4NPro/Black/Cover.svg`（蓝色面板 + 黑色握把），按 2× 渲染成 1762×1186 存 `Resources/pad_cover.png`。热区坐标按像素检测微调（右摇杆 552,306；ABXY 669/612/728/668），其余沿用驱动几何。

## 界面：照搬 GameSir Connect 的版式

配色、层级、控件全部对齐 Windows 驱动的暗色主题（色值直接从驱动前端内嵌 CSS 里取：

`--app-bg linear-gradient(90deg,#2a0a0e,#04051c)`、`--topbar-bg #705f60→#595861`、
`--widget-bg rgba(99,87,88,.3)→rgba(75,77,82,.3)`、`--theme-color #e84950`）。

| 面板 | 内容 |
|---|---|
| **总览** | 3 列 × 2 行卡片网格（Lights / 手柄舞台 / Motion，Triggers / Sticks / Buttons），顶栏换成 5 个配置档药丸 |
| **Buttons** | 左侧映射编辑器，右侧手柄 + 文字引线 + 圆标（点标注或图上按键都能选中） |
| **Sticks** | 左/右摇杆切换：死区、反死区、曲线类型、曲率、灵敏度 + 曲线图 |
| **Triggers** | LT/RT：死区、反死区、快速扳机档、曲线类型/曲率 + 仪表弧 |
| **Motion** | 体感模式、轴输出、激活方式、输出目标、重叠区、死区、灵敏度 |
| **Vibrations** | 左右握把 0–4 档 + 试震开关 |
| **Lights** | 6 种灯效 + HSV、亮度、速度，右侧手柄按所选颜色发光 |

顶栏右侧图标依次是：灯光 / 写入手柄 / 重新扫描 / 诊断 / 回到总览。子页面顶栏两侧的 `LB` `RB`
小牌子是驱动原版就有的「上一档 / 下一档」。

写配置前的固定动作和驱动一致：**先 `cmd 50 / action 2` 选中当前档，再写该档的特性**。

## 已接的协议命令

| 命令 | 载荷 | 字节布局 |
|---|---|---|
| KeyMapping `0x2B` | `key_id + 3 组 (mode,key_id) + turbo + toggle` | 10 |
| Light `0x27` | `type, index, mode, hue(u16), sat, value, brightness(0–4), speed` | 9 |
| Vibration `0x28` | `左握把, 右握把, 左扳机, 右扳机, 左扳机模式, 右扳机模式` | 6 |
| Stick `0x2D` | 4 项方向键映射 + 灵敏度/轴比 + 4 组死区(u16) + 曲线 5 点 + 反转 | 55 |
| Motion `0x2C` | imu, 激活方式, 触发键×3, 轴, 输出 + 4 组死区 + 曲线 5 点 + 反转 | 52 |
| Trigger `0x30` | `trigger_id + 曲线 5 点(u8×2) + 类型/曲率 + 快速扳机 + press/release` | 16 |
| ReportRate `0x26` / ChargeSleep `0x24` | `rate_hz(u16)` / `休眠分钟 + 充电底座` | 2 / 2 |

全部按 `main.js` 里的 `encodeLight / encodeVibrationConfig / encodeStick / encodeMotion /
encodeTrigger` 逐字段复刻。**读写都是 read-modify-write**：先 Query 把整块载荷读回来，
界面上只覆盖用户改的那几个字段，剩下的原样写回去 —— 所以没在界面里露出来的字段不会被默认值冲掉。

宏（`0x2F`）、配置档改名（`0x33`）、校准（`0x25`/`0x2A`）仍未接。

手柄图直接用 GameSir Connect（Windows 版）里的官方矢量素材
（`dist/electron/static/devices/T4NPro/Black/Cover.svg`，渲染成 2x PNG 放进 `Resources/pad_cover.png`），
点击热区按该矢量图的几何反算，不画第二套手柄造型 —— 之前那版自建 3D 模型已经删掉。

命令行自检 / 设备诊断（不弹窗口）：

```bash
bash build.sh --selftest   # 帧编解码 + HID 枚举
bash build.sh --probe      # 逐个接口试探 BaseInfo
```

## 快速开始

```bash
python3 -m venv .venv
.venv/bin/pip install hidapi

# 1. 有线插上手柄，先确认能不能认出来
.venv/bin/python gsctl.py probe

# 2. 读硬件信息
.venv/bin/python gsctl.py info

# 3. 把当前所有映射存一份（改之前一定要做）
.venv/bin/python gsctl.py dump > backup.txt

# 4. 改键
.venv/bin/python gsctl.py set M1 --to A          # 背键 M1 映射成 A
.venv/bin/python gsctl.py set M2 --to LB         # M2 映射成 LB
.venv/bin/python gsctl.py set M3 --to A --turbo 12   # M3 映射成 A 并连发
.venv/bin/python gsctl.py set M4 --to L1 --to R1     # M4 触发时同时按下 LB+RB

# 5. 反悔
.venv/bin/python gsctl.py reset M1
```

按键名字同时支持三种写法：`M1` / `FL1` / `36`，`A` / `CRO` / `1`，`LB` / `L1` / `4`。

## 连接与协议边界

T4N Pro（NovaPro / Super Nova）有两条不同路径：蓝牙时 macOS 把它呈现为
`054C:05C4 / DUALSHOCK 4`；USB 时本机枚举为 `3537:100E`，并暴露 GameSir vendor HID
usage page `0xFFA0`。这并不表示 C3 报文可用。

USB `3537:100E` 在本机暴露两组 `FFA0` 报告。其中 Output `07`（32 字节）和 Input
`06`（64 字节）属于同一个复合 HID 接口。macOS 将该接口的主使用页标为 `0001`，因为它也声明
键盘和鼠标用途。App 读取原始 HID 描述符来选出 `07/06`，不依赖主使用页。
独立的 `05/04` 接口在只读查询中没有返回响应。

本机复合 HID 接口标有 `RequiresTCCAuthorization`。如果 App 显示需要输入监控，在 macOS
「系统设置 → 隐私与安全性 → 输入监控」中为当前 App 开启权限，然后退出并重新打开。
App 只处理这个手柄的 SAPJoy 输入报告 `06`。配置连接要等手柄返回设备信息才能确认。

## T4N Pro 当前支持状态

- 已纠正协议族：官方 `main.js` 将 T4NPro 路由到 `proxyT4NPro`，并加载 `sapjoyuniapis_x86_v1.0.16`；社区协议记录也把 T4N Pro / NovaPro 归到旧版 SAPJoy `0xFFA0` 路径。`sapjoyuniapis_t4n2` 服务的是其他型号。[协议记录](https://github.com/notjiccu/wireless-device-battery-monitor/blob/main/docs/gamesir_sapjoy.md)
- Mac App 已加入 SAPJoy 设备信息、`05/02` 按键映射读取，以及带读回比对和回滚的 `05/01` + `08/03` 写入流程；只允许手柄键互改，暂不开放键鼠、连发和切换模式。已在本机有线 `100E` 上收到设备信息回包，仍需验证映射和断电重连后的保存结果。临时签名的构建更新后可能需要在输入监控中移除旧条目并重新添加。
- T4N Pro 的“恢复默认”按钮暂时禁用：当前还没有本机固件默认映射表，写空块会把按键取消绑定，不能冒充恢复出厂默认。
- `05/02` 查询格式和 16 字节映射块来自公开 Super Nova/T4N Pro Linux 实现；其报告使用 `07/06`。该项目声明真机写入验证集中在 2.4 GHz 接收器，不能据此宣称本机 USB `100E` 已验证。[实现源码](https://github.com/KOSTAAAA2/tarantula-studio/blob/main/tarantula_studio/core/supernova.py)
- 官方 DLL 提供 `GetKeyMappingHSV(device,page,key)` / `SetKeyMappingHSV(device,mapping)`。随包头文件列出旧 SAPJoy 命令号 `0x0A`（get）/ `0x09`（set），HSV 映射结构为 17 字节。该头文件的编译目标标成 T3XS/G3V2，因此命令 ID 和结构是强线索，但还不能据此假定 T4N Pro 的 HID frame、page 规则和 ACK 与它完全相同。
- 独立项目 [OpenSir](https://github.com/pendiego/OpenSir) 也记录了 Nova Pro/Tarantula Pro 的 SAPJoy 协议，并提醒其配置尚未实机确认；因此本项目的写入流程仍需在这只 USB `100E` 上验证。
- T4N Pro 的摇杆、体感、扳机、震动和灯光使用独立的 SAPJoy 页面。打开页面会读取设备当前值。修改后点击「写入并保存」，App 先核对原值、再写入并读回、最后保存。对不回应的参数组不显示可编辑的默认值。
- 在本机 USB `3537:100E` 已读回五类设置。样本：灯光亮度 50、流光模式，左右马达 75%，扳机按下/松开阈值 10/20。五类设置的更改及断电后持久性还未在本机验证。方向映射目前支持映射成单个手柄按键。
- 蓝牙 `054C:05C4` 的 DS4 身份只说明游戏输入模式；目前没有确认该模式下可访问 SAPJoy 配置通道。

## 已知边界

- 键盘/鼠标映射（`map_mode` 2/3/5）的码表还没提取，工具目前只做手柄键之间的映射
- 宏、配置档改名、摇杆/扳机校准还没接（载荷结构已提取，界面没做）
- 摇杆/体感/扳机的死区数值单位还没在真机上标定，滑块范围是按读回的当前值动态撑开的
- 批量写入（cmd 53）没实现，现在是逐键写，改 10 个键就是 10 个来回，稍慢但可靠
- 原生版的 HID 通道组合是自动试探的（见下），没有真机验证过哪一种生效
- T4N Pro 的 SAPJoy 映射读写帧来自公开 Super Nova 实现，尚未由这只 USB `3537:100E` 真机确认；也未验证断电重连后的持久性

## 原生版实现要点

**通道自动试探。** node-hid 在 Mac 上只走 output report + input callback 一条路，
但 IOKit 层还有另外三种可能（feature report 写入 / GetReport 轮询回读）。
所以识别设备时会把 4 种组合各试一次，谁能拿回合法 BaseInfo 帧就用谁，
结果缓存进 UserDefaults，下次启动直接用：

| 写 | 读 | 说明 |
|---|---|---|
| output | callback | node-hid 走的就是这条 |
| output | poll | 设备回包走 feature report 时 |
| feature | poll | 配置通道是 feature report 时 |
| feature | callback | 少见组合，兜底 |

顶栏右下角显示当前生效的组合（如 `output+callback`），「诊断」面板能看到每个 HID
接口为什么被跳过（Apple 自家设备 / 内置总线 FIFO / 报文不足 64 字节）。

**编译工具链。** 这个环境里 `sandbox-exec` 应用不了 profile，导致 Xcode 的
`swift-plugin-server` 起不来、`@State` 宏展开失败。`build.sh` 里给 swiftc 加了
`-disable-sandbox` 解决；工具链选择也是实测 typecheck 通过才用。

## 文件

| 文件 | 内容 |
|---|---|
| `PROTOCOL.md` | 从 Electron 包里提取的完整协议说明 |
| `gsctl.py` | 命令行工具（Python + hidapi） |
| `SwiftUI/` | 原生应用源码（`Sources/*.swift`、`build.sh`、`tools/`） |
| `SwiftUI/Sources/Design.swift` | 驱动色板与控件（卡片 / 芯片 / 滑块 / 区间滑块 / 开关 / 曲线图 / 仪表弧） |
| `SwiftUI/Sources/Shell.swift` | 顶栏、导航、底栏、手柄舞台 |
| `SwiftUI/Sources/Pages.swift` | 七个面板 |
| `SwiftUI/Sources/Configs.swift` | 灯光 / 震动 / 摇杆 / 体感 / 扳机的载荷结构 |
| `SwiftUI/Resources/pad_cover.png` | 手柄正面图，取自 GameSir Connect 的 `T4NPro/Black/Cover.svg`（2x 渲染） |
