import SwiftUI
import IOKit.hid
import GameController

@main
struct PadLearner: App {
    init() {
        if CommandLine.arguments.contains("--selftest") { selfTest(); exit(0) }
    }
    var body: some Scene {
        Window("手柄适配助手",id:"main") { Panel().preferredColorScheme(.dark) }
            .windowResizability(.contentMinSize)
    }
}

struct Panel: View {
    @StateObject private var g = Guide()
    @State private var unplug = false
    @State private var confirm = false
    let blue = Color(red:0.49,green:0.76,blue:1)
    var body: some View {
        VStack(spacing:20) {
            HStack {
                Image(systemName:"gamecontroller.fill").font(.title).foregroundStyle(blue)
                Text("手柄适配助手").font(.title2.bold())
                Text("本地登记").foregroundStyle(.secondary)
                Spacer()
                Button(g.waitingForUSB ? "检测新手柄" : "插拔识别") {
                    if g.waitingForUSB { g.scan(detectNew:true) } else { unplug = true }
                }.disabled(g.running)
                Button("重新扫描") { if g.trials.isEmpty { g.scan() } else { confirm = true } }.disabled(g.running)
                Button("导出 JSON") { g.save() }
                    .buttonStyle(.borderedProminent).disabled(g.running)
            }
            HStack(alignment:.top,spacing:18) {
                VStack(alignment:.leading,spacing:12) {
                    Text("设备信息").font(.headline)
                    TextField("手柄型号",text:$g.model)
                    TextField("连接方式与模式",text:$g.mode)
                    if g.input.learningUSB || (g.input.connected && g.input.identified == nil) {
                        Text("只读采集 · 请核对型号与连接模式").font(.caption).foregroundStyle(blue)
                    } else if let match = g.input.identified {
                        Text(match.label+" · "+match.id).foregroundStyle(blue)
                        if let config = g.input.config {
                            if let reader = g.input.stream {
                                Button(reader.info.requested ? "停止实时上报" : "请求实时上报") {
                                    let enable = !reader.info.requested
                                    g.status = reader.subscribe(enable) ? (enable ? "请求已发送，请观察帧数是否增长" : "已发送停止请求") : "请求失败，请检查输入监控权限"
                                }.disabled(g.running)
                            }
                            Button("打开 USB 配置") { g.configure() }.disabled(g.running)
                            Text(config+" · 由 GameSir Connect 核验").font(.caption)
                        } else {
                            Text("已识别型号 · 仅采集接口和输入").font(.caption)
                        }
                    }
                    Divider()
                    Text("输入来源").font(.headline)
                    ScrollView {
                        VStack(alignment:.leading,spacing:12) {
                            ForEach(g.input.readers.indices,id:\.self) { i in
                                let r = g.input.readers[i]
                                Text("HID \(i)   "+r.info.vidPID+" · "+r.info.transport)
                                    .font(.system(.body,design:.monospaced))
                                Text(r.info.usage+"   "+(r.info.opened ? "\(r.count) 帧" : (r.info.metadataOnly ? "仅接口信息" : "未打开"))).foregroundStyle(.secondary)
                                Text("输入 \(r.info.input) · 输出 \(r.info.output) · 特征 \(r.info.feature) B")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if let c = g.input.controller {
                                Text("GameController").foregroundStyle(blue)
                                Text(c.vendorName ?? "系统手柄")
                            }
                            if !g.input.connected { Text(g.waitingForUSB ? "插入手柄后点「检测新手柄」" : "连接手柄后点「重新扫描」") }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    if !g.input.permission {
                        Button("打开输入监控设置") {
                            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                        }
                    }
                    Text("请只连接一只手柄。若始终没有输入，可直接导出资料。切换模式前请先导出。").font(.callout).foregroundStyle(.secondary)
                }.frame(width:214).padding(18).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:16))
                VStack(spacing:14) {
                    HStack {
                        Picker("",selection:$g.free) {
                            Text("按键登记").tag(false)
                            Text("自由测试").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(width:190).disabled(g.running)
                        Spacer()
                        Text("已匹配 \(g.learned) / \(Prompt.all.count)").foregroundStyle(blue)
                    }
                    if !g.free { guide }
                    else { Text("按下已登记的键，检查是否同时误亮其他键。候选结果仍需人工核对。").foregroundStyle(.secondary) }
                    if g.free || g.prompt.stick {
                        HStack(spacing:30) {
                            ForEach(["左摇杆","右摇杆"],id:\.self) { name in
                                StickPlot(label:name,capture:g.trials.last { $0.key == name }?.stick,live:g.live)
                            }
                        }
                    }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:7) {
                        ForEach(Array(Prompt.all.enumerated()),id:\.offset) { i,p in
                            let trial = g.trials.last { $0.key == p.id }
                            let amount = trial.map { g.strength($0) } ?? 0
                            let matched = trial?.outcome == "candidate"
                            Button {
                                g.index = i; g.free = false; g.status = ""
                            } label: {
                                VStack(spacing:3) {
                                    Text(p.id).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.7)
                                    if g.free && matched {
                                        ProgressView(value:amount).progressViewStyle(.linear).padding(.horizontal,7)
                                    }
                                }.frame(maxWidth:.infinity,minHeight:36)
                                .background(amount > 0.15 ? blue.opacity(0.62) : matched ? Color.mint.opacity(0.18) : .white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                                .overlay(RoundedRectangle(cornerRadius:8).stroke(i == g.index && !g.free ? blue : .clear))
                                .overlay(alignment:.topTrailing) {
                                    if trial != nil && !matched { Text("–").foregroundStyle(.orange).padding(.trailing,4) }
                                }
                            }.buttonStyle(.plain).disabled(g.running)
                        }
                    }
                    Text(g.status).font(.callout).foregroundStyle(blue).frame(height:30)
                    Spacer(minLength:0)
                    TextField("备注：固件版本、异常按键、误亮情况等",text:$g.notes)
                }
            }
            Text("报告包含手柄接口、输入样本和备注，仅保存到你选择的位置。请检查后再分享。").font(.caption).foregroundStyle(.secondary)
        }
        .padding(24).frame(minWidth:900,minHeight:690)
        .background(Color(red:0.05,green:0.085,blue:0.135))
        .onAppear { g.scan() }
        .onDisappear { g.timer?.invalidate(); g.input.readers.forEach { $0.close() } }
        .alert("请先拔下目标手柄",isPresented:$unplug) {
            Button("取消",role:.cancel) {}
            Button("已拔下，开始识别") { g.scan(markBaseline:true) }
        } message: {
            Text("将清空本次登记，请先导出。下一步只连接这一只 USB 手柄，不要插入其他设备。助手会读取新增接口的原始输入。")
        }
        .alert("重新扫描会清空本次登记记录",isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("清空并扫描",role:.destructive) { g.scan() }
        }
    }

    var guide: some View {
        VStack(spacing:12) {
            Text(g.prompt.id).font(.system(size:30,weight:.bold)).foregroundStyle(blue)
            Text(g.hint).font(.title3.weight(.medium))
            if g.running {
                ProgressView(value:min(1,g.elapsed/g.ends.last!)).progressViewStyle(.linear)
                Button("取消本次") { g.tick = -1 }
            } else {
                HStack {
                    Button(g.current == nil ? "开始登记" : "重新登记") { g.begin() }
                        .buttonStyle(.borderedProminent).disabled(g.waitingForUSB || g.input.ambiguous || (g.input.controller == nil && !g.input.readers.contains { $0.info.opened }))
                    Button(g.current?.outcome == "candidate" ? "下一项" : "跳过") { g.next() }
                }.controlSize(.large)
            }
        }.frame(maxWidth:.infinity,minHeight:145)
        .background(.blue.opacity(0.1),in:RoundedRectangle(cornerRadius:16))
    }
}
