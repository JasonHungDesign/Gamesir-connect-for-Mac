# GameSir Connect 配置协议（从 Electron 包里提取）

> **适用范围：通用 C3 64 字节报文。不要直接用于 T4N Pro。** T4N Pro / NovaPro 使用独立 SAPJoy HID 路径。App 已接入 Super Nova 公开协议的设备信息、映射读取、按键改映射和保存流程；但 `3537:100E` 有线接口仍未完成真机验证，不能把代码接入当成已验证可写。

来源：`GameSir Connect v1.14.5`（`app.asar` → `dist/electron/main.js`）
提取日期：2026-12-06
合法用途：互操作性。协议为设备通信格式，非版权内容；固件二进制未包含在内。

---

## 1. 结论

对支持本文 C3 协议的设备，Mac 上改配置**不需要内核扩展**。
配置通道是普通 HID 报文，用户态就能实现；本文 C3 通道不适用于 T4N Pro。

Windows 的 Nexus / Connect 之所以看起来像“驱动”，只是因为它同时做了三件事：
枚举设备、拼 64 字节报文、把 UI 的选择翻译成报文。第三件事是纯软件，可以照抄。

---

## 2. 传输层

| 项目 | 值 |
|---|---|
| 总线 | USB HID（有线）或 HID over GATT（蓝牙/接收器） |
| Report ID | `0x00` |
| 报文长度 | 帧固定 64 字节，写入时前置 report id → 共 65 字节 |
| 写入 | `hid.write(b"\x00" + frame64)` |
| 读取 | 设备返回的 input report 首字节是 report id，需先剥掉 |

原始实现（node-hid）：

```js
writeFrame(cmd, action, payload) {
  const frame = encodeFrame(cmd, action, payload);   // 64 字节
  this.hid.write([0, ...Array.from(frame)]);         // 前置 report id 0
}
```

---

## 3. 帧格式

```
偏移   长度   字段
0      1     command
1      1     action
2      1     length          总长度 = payload 长度 + 4（单字节，最大 64）
3      n     payload
3+n    1     checksum = (byte[0..length-2] 累加) & 0xFF
其余         0 填充到 64 字节
```

**校验和是简单累加，不是 CRC。** 实现里写得很直白：

```js
let o = 0;
for (let i = 0; i < n - 1; i++) o = 255 & (o + buf[i]);
buf[n - 1] = o;
```

注意：读取时首字节 report id 为 `0`，参与累加也不影响结果，所以收发两侧算法可以共用。

---

## 4. action

| 名 | 值 |
|---|---|
| Query | 0 |
| Write | 1 |
| Reset | 2 |
| Test | 3 |

Query 和 Write 并不是“不写入”和“写入”的区别 —— 两者都发同一帧，只是 action 字段不同，设备据此决定是返回当前值还是接受新值。

---

## 5. command 表

| 名 | 值 | 用途 |
|---|---|---|
| BaseInfo | 32 | 设备信息（MAC、硬件/蓝牙/固件版本、生产日期） |
| Heartbeat | 33 | 心跳 |
| EnterUpgrade | 34 | 进 DFU |
| RawReport | 35 | 原始输入上报开关 |
| ChargeSleep | 36 | 充电休眠 |
| Calibration | 37 | 校准 |
| ReportRate | 38 | 回报率 |
| Light | 39 | 灯光模式 |
| Vibration | 40 | 震动 |
| DpadDiagonalLock | 41 | 十字键斜向锁定 |
| FineCalibration | 42 | 精细校准 |
| **KeyMapping** | **43 (0x2B)** | **单键映射** |
| Motion | 44 | 体感 |
| Stick | 45 | 摇杆曲线 |
| StickCenter | 46 | 摇杆回中 |
| Macro | 47 | 宏 |
| Trigger | 48 | 扳机 |
| DpadStickSwap | 49 | 十字键/摇杆互换 |
| ProfileSwitch | 50 | 切换配置档 |
| ProfileName | 51 | 配置档命名 |
| ComboKeyTurbo | 52 | 组合键连发 |
| KeyMappingBatch | 53 (0x35) | 批量映射 |
| DongleVersion | 54 | 接收器版本 |
| PrivateInputReport | 244 | 带按键状态的私有上报 |
| KeyMappingBatchReport | 245 | 批量映射上报 |
| RgbColorReport | 246 | RGB 上报 |

---

## 6. KeyMapping（cmd 43）载荷 —— 改键就是用这条

固定 10 字节：

```
[0]  key_id        要改的那个键（见下表）
[1]  mapping_id    有效映射个数 0–3（0 = 无映射，1 = 单键，2/3 = 组合键）
[2]  map[0].map_mode
[3]  map[0].map_key_id
[4]  map[1].map_mode
[5]  map[1].map_key_id
[6]  map[2].map_mode
[7]  map[2].map_key_id
[8]  turbo_times  0–30（连发次数）
[9]  toggle       0/1（按下切换 vs 按住生效）
```

对应源代码：

```js
function encodeKeyMapping(e) {
  const t = Buffer.alloc(10);
  write8(t, 0, e.key_id);
  write8(t, 1, e.mapping_id);
  const map = e.map || [];
  for (let i = 0; i < 3; i++) encodeMapEntry(map[i]).copy(t, 2 + 2*i);
  write8(t, 8, e.turbo_times);
  write8(t, 9, e.toggle);
  return t;
}
function encodeMapEntry(e) {
  const t = Buffer.alloc(2);
  write8(t, 0, e.map_mode);
  write8(t, 1, e.map_key_id);
  return t;
}
```

### map_mode 取值

从 `decodeMap` 反推：

| 值 | 含义 |
|---|---|
| 0 | 不映射（原样） |
| 1 | 手柄按键（`map_key_id` 用下面的 key_id 表） |
| 2 / 3 / 5 | 键盘 / 鼠标 / 多媒体（`map_key_id` 走另一张 HID 码表，未提取） |
| 4 | Shift（切到 Shift 配置档） |

所以要「把背键改成 A / 把 L1 和 R1 互换」这类需求，只需要 `map_mode=1`，不依赖那张未提取的键盘码表。

---

## 7. key_id 表

| 名 | 值 | 物理位置 |
|---|---|---|
| CIR | 0 | B（下） |
| CRO | 1 | A（右） |
| TRI | 2 | Y（上） |
| SQU | 3 | X（左） |
| L1 | 4 | LB |
| L2 | 5 | LT |
| L3 | 6 | 左摇杆按下 |
| R1 | 7 | RB |
| R2 | 8 | RT |
| R3 | 9 | 右摇杆按下 |
| Sel | 10 | View / − |
| Sta | 11 | Menu / + |
| Left | 12 | 十字左 |
| Right | 13 | 十字右 |
| Up | 14 | 十字上 |
| Under | 15 | 十字下 |
| FL1 | 36 | 背键 M1 |
| FR1 | 37 | 背键 M2 |
| FL2 | 38 | 背键 M3 |
| FR2 | 39 | 背键 M4 |
| FL3 | 40 | 背键 M5 |
| FR3 | 41 | 背键 M6 |
| Camera | 45 | 截图键 |
| NC | 255 | 无 |

（A/B/X/Y 的映射顺序是 Nintendo 语义：`CIR=0` 对应 B。这是 GameSir 的原始命名，照抄不改。）

固件侧还有一套更细的枚举（`gs_pc3.h` 的 `SAPJoyUniKey`），包含摇杆八方向 `0xEF–0xFD` 和体感四向 `32–35`，用于「摇杆方向映射成按键」的场景。

---

## 8. 配置档

```js
C3_PROFILE_INDEX = { Profile1: 0, Profile2: 1, Profile3: 2, Profile4: 3, Shift: 4 }
```

### 8.1 一共五份，每份都是完整一套

档 1–4 加一个 Shift 档，**共 5 个独立槽位**。不是「全局一套 + 每档只存映射」——
每档里都是完整的 10 项特性（`createC3ProfileFeatures` 的清单）：

```
ProfileName → KeyProfiles → Sticks → Motion → Triggers
→ Light → BasicInfo(震动) → GamepadInfo(休眠) → GlobalSetting(回报率) → DPad
```

即换档 = 整套参数一起换：映射、宏、摇杆曲线、扳机、体感、灯色、震动强度、休眠、回报率。

### 8.2 槽位是「当前上下文」，不是参数

读写都靠一条隐式状态机：先选中槽，后面所有命令都落到这个槽里。

```js
async readProfileInternal(idx) {
  await protocol.selectProfileDataAccess(protocolIndex(idx));  // cmd 50 action 2
  for (const f of features) await f.read(ctx);                  // cmd 43/44/45/48/39/40/36/38/41/51
}
async savePropertyInternal(idx, property) {
  await protocol.selectProfileDataAccess(protocolIndex(idx));
  await feature.write(ctx);
}
```

所以单发 `cmd 43 Query` 只带 `key_id`，档位信息完全来自上一次选槽。

### 8.3 档位索引的两套编号

| renderer（UI/JSON） | 1 | 2 | 3 | 4 | `"Shift"` |
|---|---|---|---|---|---|
| 协议（帧里） | 0 | 1 | 2 | 3 | 4 |

`protocolIndex("Shift") = 4`，`rendererIndex(4) = "Shift"`。混用会写错档。

### 8.4 Shift 档怎么用

把某个键映射成 `map_mode = 4`（`map_key_id = 0`），按住那一刻临时套用第 5 份配置，松开回原档。
典型用法：按住某背键切灵敏度/切连发。`map_key_id = 1` 则是切过去后锁住（toggle）。

### 8.5 档名

`cmd 51` 载荷 = **1 字节槽位 + 32 字节 UTF-8**（`Buffer.alloc(33)`，`slice(0, 32)`）。
中文每字 3 字节，所以实际约 10 个汉字；超长直接截断（可能截断在多字节中间，取名字时要自己控长）。

### 8.6 切档

`cmd 50`，payload `[cfg_idx]`。驱动从 `ReadCurrentProfileAck` 读到当前档号时，
若发现是 `0`、`> 4` 或 Shift，会**强制切回档 1** —— 即 Shift 只是临时态，不当作「当前档」保存。

配置存在手柄里，拔下来换台机器也带着 —— 这就是为什么「借一台 Windows 写一次」是有效的。

---

## 9. 设备识别

`main.js` 里没有静态 VID/PID 表，是按 HID 接口枚举后**发命令试探**的：
先发 BaseInfo（cmd 32）Query，能正常返回合法帧的就是目标设备。

这比硬编码 VID/PID 更可靠 —— 同一家的不同型号、以及以后的新型号都能被认出来。

BaseInfo 响应解析（payload）：

```
[0..5]   MAC
[6..7]   硬件版本 (u16 LE)
[8..9]   蓝牙版本 (u16 LE)
[10..11] 固件版本 (u16 LE)
[12..13] 生产年份 (u16 LE)
[14]     月
[15]     日
```

---

## 10. 另一套旧协议（仅供参考）

`app/resources/dfu/gs_pc3.h` 是固件侧的 `SAPJoyUni` 协议定义，929 行，带完整中文注释，
覆盖 cmd 0–48：HSV 灯光、5 点摇杆曲线、宏步骤、体感映射等。

该头文件记录的是较早的 `SAPJoyUni` 设备协议（例如 T3XS / G3V2）；公开的 GameSir SAPJoy
设备信息帧也使用 SAPJoy 家族，但这不证明 T4N Pro 的配置命令与此头文件完全相同。
T4N Pro / NovaPro 使用 `0xFFA0` 厂商 HID。USB `3537:100E` 的复合接口在 macOS
上报告主使用页 `0001`，原始描述符的 `FFA0:0001` 集合声明 Output `07`（32 字节）和
Input `06`（64 字节）。独立的 `FFA0:0001` 接口声明 Output `05`（64 字节）和 Input `04`
（32 字节），此前对它发送 `[03 0A 01]` 没有回包。
App 使用前一组接口读取 `GetDeviceInfo`。取得输入监控授权后，在本机 `3537:100E` 有线模式
实测发出 `07 03 0A 01`（32 字节），收到 Input `06` 的 64 字节回复，内容以
`0E 0A 01` 起始，末尾外观版本字段为 `00`。尚未实测读取和保存映射。
未取得此二进制的输入监控授权时，macOS 会拒绝打开接口（`0xE00002E2`）。
[SAPJoy 设备信息记录](https://github.com/notjiccu/wireless-device-battery-monitor/blob/main/docs/gamesir_sapjoy.md)

Connect 1.14.5 把设备信息载荷首字节 `id` 作为型号 ID，T4N Pro 为 `03`。载荷最后一字节
`type` 用于外观版本，例如 Black 为 `00`、Hatsune Miku 为 `02`。确认型号后才启用映射读取。

该头文件将 `SetKeyMappingHSV` 列为 `0x09`、`GetKeyMappingHSV` 列为 `0x0A`，HSV 映射结构为
17 字节；官方 Connect 的 T4NPro proxy 确实调用这两项 DLL API。它们是恢复帧格式的重要线索，
但还没有在 T4N Pro 的原始 HID 报文上验证 `page/key` 参数布局和应答格式。

本文前述 C3 命令与 SAPJoy 命令不可混用。连接类型需按型号、usage page 和 report ID 分别确认。

---

## 11. 参数分级：固件内 / 运行时 / 驱动独占

判断依据是「这条报文写给了谁」。C3 帧的配置类命令**全部落在手柄自己的 4 个 profile 槽里**
（外加一个 Shift 档），由手柄固件执行，与主机操作系统无关 —— Windows 写一次、Mac 直接用，反之亦然。

写配置前的固定动作（`main.js` 里 `createC3ProfileFeatures` 的实现）：

```js
for (const key of C3_PROFILE_KEYS) {
  await protocol.selectProfileDataAccess(protoIndex);  // cmd 50, action 2
  await writeOneKey(key);                              // 再发 cmd 43
}
```

即：**先用 cmd 50 / action 2 选中槽位，再写该槽的特性**。不选槽直接写，会落到当前正在用的档上。

### 11.1 写进固件（跨平台，Mac 直写即持久生效）

| 参数 | 命令 | 载荷要点 |
|---|---|---|
| 按键映射 | 43 / 53 批量 | `key_id + 最多 3 个 map 项 + turbo 0–30 + toggle` |
| 宏 | 47 | 6 个背键，最多 16 步；每步 `延时/按住/键码`，含循环与循环间隔 |
| 配置档 + 名称 | 50 / 51 | 4 档 + Shift；名称是 ASCII 字符串 |
| 摇杆 | 45 + 46 | 死区（起/止/反死区）、曲线（type 0–3 + 曲率 + 5 点）、方向反转、轴比、灵敏度、右摇杆可输出为鼠标（DPI） |
| 扳机 | 48 | 5 点曲线、type/曲率、快速扳机（quick_mode 1/2 + press/release 点） |
| 体感 | 44 | Aim / Tilt 两套：激活方式、轴向、触发键（最多 3）、死区、5 点曲线 |
| 灯光 | 39 | 模式（关/单色/呼吸/彩虹/多彩/跟电量）、HSV、亮度、速度，左右可独立 |
| 震动强度 | 40 (Write) | 左/右握把 0–4 档、LT/RT 马达 0–4 档 + 扳机马达模式 |
| 十字键 | 41 / 49 / 52 | 斜向锁、十字↔左摇杆互换、组合键连发 |
| 回报率 | 38 | 档位值（`rate_hz`） |
| 休眠 / 充电底座 | 36 | 休眠分钟数、智能启停开关 |
| 校准 | 37 / 42 | 摇杆与扳机的中心/行程，结果写设备 |

### 11.2 只对「当次运行」有效（不构成配置）

| 行为 | 命令 | 说明 |
|---|---|---|
| 心跳 | 33 | 驱动每秒一次保活；停发不影响已写入的配置 |
| 原始上报开关 | 35 | 打开后走 PrivateInputReport（cmd 244）回按键原始状态 |
| 试震 | 40 action 3 | `left/right_grip_strength` + `duration_ms`，响完即止 |
| 宏录制 | 47 action 3/4/5 | 录制在设备侧进行，录完再写回宏槽 |
| 槽位访问选择 | 50 action 2 | 写配置前的上下文切换 |

### 11.3 Windows 驱动独有（Mac 上无对应实现）

| 功能 | 为什么 Mac 做不了 / 怎么做 |
|---|---|
| 固件升级 | `enterUpgrade()`（cmd 34）让设备进 bootloader，变成**可移动 U 盘**；驱动随后用 `powershell Get-WmiObject Win32_LogicalDisk`（`DriveType -eq 2`）找卷并写入固件包。机制本身是「往卷里拷文件」，macOS 走 `/Volumes` 理论上可行，但没有官方 dfu 包、也没有回滚手段，砖机风险高，不建议做 |
| 旧型号 SDK | `sapjoyuniapis_*.dll` 是厂商 Windows API；SAPJoy 设备的 HID 互操作仍可在用户态实现，但 T4N Pro 配置帧尚未恢复 |
| XInput 探测 / 试震 | `XInputUtil_x86.dll` 的 `XInputGetCaps` / `IsConnected` / `Rumble`。C3 设备不必依赖它：设备识别用 BaseInfo（cmd 32）试探，试震用 cmd 40 action 3 |
| 驱动界面偏好 | 语言、主题、开机启动、游戏库索引 —— 存在驱动本地 config，与手柄无关 |

### 11.4 需要实测的一点：键鼠类映射

`map_mode` 2 / 3 / 5（键盘 / 鼠标 / 多媒体）**是写进固件的**，不存在「驱动翻译」这一层。
但设备必须通过**带键盘/鼠标 HID 接口的模式**连接才能真的发出键鼠事件；若枚举成 Xbox 模式，
Mac 只看到一个 gamepad，映射出来的键鼠就没有落脚点。同理「右摇杆输出鼠标」（`mouseDpi`）。

结论：`map_mode=1`（映射成手柄按键）在 Mac 上稳；`2/3/5` 要按连接模式实测。

---

## 12. 待补

### T4N2/N2S 命令与 DLL 帧布局（其他机型，不适用于 T4N Pro）

T4N2 的 `main.js` 定义了独立的 N2S 命令表，并调用
`SAPJoyUniDevice_N2S_Execute(command, action, payload, payloadLength, response, responseLength)`。
其中 KeyAdvanceMapping=`99 (0x63)`、MotionAdvanceConfig=`100 (0x64)`、
StickAdvanceConfig=`101 (0x65)`、ProfileSwitch=`252 (0xFC)`；Query/Write/Reset 为 `0/1/2`。
KeyAdvanceMapping 的载荷为 10 字节。普通按钮映射仍由 `GetKeyMappingHSV` /
`SetKeyMappingHSV` 处理，不能把 KeyAdvanceMapping 当作普通按键映射命令。

对 `sapjoyuniapis_t4n2_x86_v2606151.dll` 的 `N2S_Execute` 发送路径静态反汇编可见：
`[reportID=0, command, action, length=payloadLength+4, payload, checksum]`，总长度为
`payloadLength+5`，校验是 command 到 payload 末尾的 8 位累加；响应缓存区为 64 字节。
这是 T4N2 DLL 的 N2S 通用执行路径，不足以证明普通 `GetKeyMappingHSV` 最终使用同一封包，
也未确认普通命令的 report ID、回包格式和保存帧。T4N Pro 在官方驱动中走另一套
`sapjoyuniapis_x86_v1.0.16.dll`，因此本节结论不能用于 T4N Pro。

### 普通按键映射 API 的专用分支

以下是对 T4N2 DLL 的探索记录，仅适用于 T4N2。普通映射命令与上面的 N2S
`KeyAdvanceMapping=0x63` 是两条不同路径：

| 操作 | DLL 内部命令 | 输入载荷长度 | 回包缓存 |
|---|---:|---:|---:|
| GetKeyMappingHSV | `0x0A` | 1 字节（键索引参数） | 64 字节 |
| SetKeyMappingHSV | `0x09` | 17 字节（DLL 内部映射结构） | 64 字节 |

Set 的 17 字节输入会从 `SAPJOYUNI_KEYMAPPING_HSV` 字段序列化；JS 结构至少包含
`page/key/trigger/color[4]/mappingKey/toggle/turboMode/turboTimes/mappingType/gamepadKeyCount/mappingCode[8]`。
`Get` 的单字节索引究竟是 key 还是 page+key 的压缩形式、普通命令使用的 report ID、回包结构，
以及 `SaveConfigPage` 对应的落盘帧，仍需从分派目标/回包解析继续确认。

这里曾分析的 PID 分派属于 T4N2 DLL，不能据此判断 T4N Pro 的 `3537:100E` 是否支持这些命令。

### T4N Pro 官方代理与 API（Connect 1.14.5）

官方 `main.js` 将型号 `T4NPro` 路由到 `proxyT4NPro`；该代理通过 `Qu` 调用 SAPJoy API，
`Qu.init()` 明确加载 `sapjoyuniapis_x86_v1.0.16.dll`。读取配置时，它对 32 个键逐一调用
`GetKeyMappingHSV(device, page=Default, key)`；改键时调用 `SetKeyMappingHSV(device, mapping)`，
并在约 500 ms 防抖后调用 `SaveConfigPage(device)`。所以 Windows UI 确实调用机内配置 API，
但这不等于我们已经恢复或实测了 USB 报文。

v1.0.16 DLL 的导出表确认上述三个入口存在。Get/Set 的导出包装器会从 SAPJoy device vtable
调用对应方法，`SaveConfigPage` 也是独立方法。官方 JS 结构 `SAPJOYUNI_KEYMAPPING_HSV` 为 21 字节：
`page/key/trigger/color[4]/mappingKey/toggle/turboMode/turboTimes/mappingType/gamepadKeyCount/mappingCode[8]`。
这只是 DLL API 的内存结构；不能和旧头文件描述的 17 字节在线载荷等同。

本地随包 `sapjoyuniapis_x86_v1.0.16.dll` 的静态核对进一步确认：PE 导出中有
`GetKeyMappingHSV`、`SetKeyMappingHSV`、`SaveConfigPage`；包装器分别分派到设备虚表偏移
`+0x38`、`+0x34`、`+0x5c`。DLL 导入 `HidP_GetCaps` / `HidP_GetValueCaps` 并使用
`ReadFileEx` / `WriteFile` 做 HID I/O。这个证据确认官方配置 API 走原始 HID 读写路径，
但导出包装器本身没有给出帧字节；本 App 采用的是公开实现解出的 `07/06` SAPJoy 帧，
仍须用本机 T4N Pro 的回包验证。

仍待确认：v1.0.16 内部的 HID 帧、命令/子命令、report ID、ACK、`3537:100E` 的 PID 分派，
以及 `SaveConfigPage` 对应的线上消息。Mac 当前看到的 `3537:100E` 游戏接口 `0xFFA0` 与官方配置
接口 `0xFFFF` 也要区分；在获得配置接口或可复现回复前，按键读取与写入不能标为已实现，
不要向手柄发送试探性写入。

### 公开 Super Nova 配置实现（待本机有线验证）

公开项目 Tarantula Studio 的 `supernova.py` / `transport.py` 为 T4 Nova Pro（Super Nova）定义了另一组
配置命令：GET 按键映射为 object/op `05/02`，参数 `[page,key]`，映射数据块 16 字节；SET 为 `05/01`；
保存为 `08/03`。其 USB/HID report 使用 Output `07`、Input `06`，普通帧为
`[reportID=07,长度,object,op,参数/数据...]`，GET 回复对应 `[reportID=06,长度,object,op,数据...]`。
设备信息只读查询请求内容 `[03,0A,01]`。项目把设备信息 type `3` 作为 Super Nova 识别门槛，
并明确表示配置命令通过真机验证的是 2.4 GHz 接收器；这不能代替 T4N Pro 有线 PID `100E` 的实机验证。

Mac app 现对每个 T4N Pro HID 接口尝试官方配置 Usage Page `FFFF`，再试游戏 vendor Usage Page `FFA0`；
每个接口按 descriptor 的 output/input report ID 配对。`IOHIDDeviceSetReport` 的 report ID 参数与带编号报告首字节都使用 Output ID；报告体由命令帧组成并按 HID report 长度补零。设备信息确认为 type `3` 后，读取按键块；
按键页只允许手柄键之间改映射。写入时保留原 16 字节块、发送 `05/01`、读回逐字节比对，
比对成功后才发送 `08/03` 保存，并在保存后再读回。如果写入、比对或保存失败，会尝试恢复原块；
尚未在本机 `3537:100E` 上获得成功应答和映射读回，也未做断电重连持久性验证。首次真机验证仍需确认 ACK、读回值和重连后配置。
App 暂时禁用“恢复默认”：手柄真实出厂映射未在本机读出，空映射块代表取消绑定，不等于恢复出厂值。

### macOS 本地实现检查（2026-12-07）

实验版 App 的 `--selftest` 模式会离线检查 C3 编解码以及 SAPJoy HID 封包：按键读取报告以
`07 05 05 02 00 [key]` 开头并补齐到 64 字节；短 ACK 的回调缓冲区无论是否包含 report ID，
都按 object/op 正确识别；超过报告长度的命令会被拒绝而不是截断。当前这次 HID 枚举未发现
`3537:100E` 或 DS4 手柄，只有 Logitech 接收器和其他外设，因此未发送 SAPJoy 请求或任何写入。
离线自检通过不代表 USB 有线握手、配置读取、写入 ACK 或掉电保存已通过。
协议参考：
[Tarantula Studio Super Nova 实现](https://github.com/KOSTAAAA2/tarantula-studio/blob/main/tarantula_studio/core/supernova.py)、
[HID 传输实现](https://github.com/KOSTAAAA2/tarantula-studio/blob/main/tarantula_studio/core/transport.py)。

- `map_mode` 2/3/5 的键盘/鼠标/多媒体码表（在 `main.js` 里，函数 `getKey(map_key_id, map_mode)`）
- KeyMappingBatch（cmd 53）的批量格式 —— 一次性写完所有键，比逐键写快得多，且更适合做「一键应用配置」
- 摇杆曲线（cmd 45）的 5 点结构体
- 蓝牙（HID over GATT）下 feature report 是否同样放行 —— 有线已验证思路，蓝牙需实测
