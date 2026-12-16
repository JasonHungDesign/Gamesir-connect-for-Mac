import SwiftUI
import UniformTypeIdentifiers

struct Report: Encodable {
    let schema = "GameSir.PadLearner.2"
    var model, mode: String
    let interfaces: [Interface]
    let packetCounts: [Int]
    let systemName: String?
    let logicalByteLayout: [String]
    let trials: [Trial]
    let diagnostics: Samples
    let notes: String
    let sampling = "25 Hz snapshots. samples[0...4] = neutral, hold, release, hold, release. Stick: neutral/right/neutral/up/neutral/circle/neutral. Last sample group = raw changes. ms relative to trial, diagnostics relative to scan. HID index and offsets start at zero. GameController is normalized logical input. Candidates are unverified."
}

@MainActor
final class Guide: ObservableObject {
    let input = Input()
    @Published var model = ""
    @Published var mode = ""
    @Published var notes = ""
    @Published var index = 0
    @Published var trials: [Trial] = []
    @Published var live: [String:[UInt8]] = [:]
    @Published var status = ""
    @Published var tick = -1
    @Published var free = false
    var windows = [Samples]()
    var raw = Samples()
    var recent = Samples()
    var scanTime = Date()
    var start = Date()
    var timer: Timer?
    let titles = ["松开所有按键，摇杆回中","操作","松开并回中","再操作一次","松开并回中"]
    var ends:[Double] {
        if prompt.stick { return [2,4.5,6.5,9,11,19,21] }
        if prompt.analog { return [2,5.5,9,12.5,16] }
        return [2,4.6,6.6,9.2,11.2]
    }
    var prompt: Prompt { Prompt.all[index] }
    var running: Bool { tick >= 0 }
    var elapsed: Double { Double(max(tick,0))/1000 }
    var phase: Int { ends.firstIndex { $0 > elapsed } ?? (ends.count-1) }
    var hint: String {
        if prompt.stick {
            if !running { return "回中 → 向右 → 回中 → 向上 → 回中 → 沿外圈转两圈" }
            return ["摇杆回中","向右推到底并保持","松开回中","向上推到底并保持","松开回中","沿外圈缓慢转两圈","松开回中"][phase]
        }
        if !running { return prompt.analog ? "缓慢按到底再松开，重复两次" : "准备好后开始，跟随提示重复两次" }
        if prompt.analog { return phase == 0 ? "完全松开扳机" : (phase % 2 == 1 ? "缓慢按到底并保持" : "缓慢松开并保持") }
        if phase == 1 || phase == 3 { return (phase == 3 ? "再次" : "") + prompt.action }
        return titles[phase]
    }
    var current: Trial? { trials.last { $0.key == prompt.id } }
    var results: [Trial] { Prompt.all.compactMap { p in trials.last { $0.key == p.id } } }
    var learned: Int { results.filter { !$0.candidates.isEmpty }.count }
    @Published var waitingForUSB = false
    func scan(markBaseline:Bool = false, detectNew:Bool = false) {
        timer?.invalidate()
        input.scan(markBaseline:markBaseline,detectNew:detectNew)
        waitingForUSB = markBaseline || (detectNew && (!input.connected || input.ambiguous))
        model = input.identified?.label ?? input.controller?.vendorName ?? input.readers.first?.info.name ?? ""
        mode = input.identified == nil ? (input.readers.first?.info.transport ?? "") : "USB 有线"
        notes = ""
        recent = [:]; live = [:]; trials = []; index = 0; free = false; tick = -1
        status = input.ambiguous ? "请只连接一个手柄，再重新扫描" : "请先动一下摇杆再松开，检查是否收到输入"
        if waitingForUSB {
            status = markBaseline ? "现在只插入目标手柄，等待几秒后点击「检测新手柄」" : "未找到唯一的 USB 手柄接口，请确认连接后再次检测"
        } else if input.learningUSB && !input.readers.contains(where: { $0.info.opened }) {
            status = "未打开输入接口，请检查权限。可直接导出接口资料"
        }
        scanTime = Date(); start = scanTime
        timer = Timer.scheduledTimer(withTimeInterval:0.04,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }
    func configure() {
        guard input.config != nil, !running else { return }
        if let reader = input.stream, reader.info.requested { reader.subscribe(false) }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/GameSir Connect.app")
        let options = NSWorkspace.OpenConfiguration()
        options.arguments = ["--page=buttons"]
        NSWorkspace.shared.openApplication(at:url,configuration:options) { _, error in
            DispatchQueue.main.async {
                self.status = error?.localizedDescription ?? "已打开 GameSir Connect，请在配置窗口核对型号后操作"
            }
        }
    }
    func begin() {
        start = Date(); windows = Array(repeating:[:],count:ends.count); raw = [:]
        tick = 0; status = ""
    }
    func update() {
        let now = max(0,Int(Date().timeIntervalSince(start)*1000))
        if running { tick = now }
        live = input.snapshot()
        for (key,b) in live {
            let frame = Frame(ms:now,bytes:b)
            if recent[key]?.last?.bytes != b {
                if recent[key,default:[]].count >= 12 { recent[key]?.removeFirst() }
                recent[key,default:[]].append(Frame(ms:Int(Date().timeIntervalSince(scanTime)*1000),bytes:b))
            }
            guard running else { continue }
            if raw[key,default:[]].count < 550 && (raw[key]?.last?.bytes != b || now - (raw[key]?.last?.ms ?? 0) >= 400) { raw[key,default:[]].append(frame) }
            if ends[phase]-elapsed < 0.72 && elapsed <= ends[phase] {
                windows[phase][key,default:[]].append(frame)
            }
        }
        guard running else { return }
        if elapsed >= ends.last! {
            let stick = prompt.stick ? stickCapture(windows,raw:raw) : nil
            let signals = stick.map { [$0.x.signal,$0.y.signal] } ?? learn(windows,analog:prompt.analog)
            let levels = prompt.analog && !prompt.stick ? signals.compactMap { signal in
                raw[signal.source].map { frames in Set(frames.compactMap { signal.value($0.bytes) }).count }
            }.max() : nil
            trials.append(Trial(key:prompt.id,outcome:signals.isEmpty ? "unresolved" : "candidate",
                                samples:windows+[raw],candidates:signals,stick:stick,levels:levels))
            tick = -1
            if let levels { status = levels > 2 ? "采到 \(levels) 个不同值 · 疑似连续行程" : "仅采到开关变化 · 请核对扳机模式"; return }
            status = signals.isEmpty ? "未找到两次一致的变化，可重试或跳过" : "已匹配两次输入，可进入下一项"
        }
    }
    func next() {
        if current == nil { trials.append(Trial(key:prompt.id,outcome:"skipped",samples:[],candidates:[])) }
        if index+1 < Prompt.all.count { index += 1 } else { free = true }
        status = ""
    }
    func strength(_ trial:Trial) -> Double {
        if let stick = trial.stick { let point = stick.point(live); return min(1,hypot(point.x,point.y)) }
        let signals = trial.candidates
        let logical = signals.filter { $0.source == "GameController" }
        return (logical.isEmpty ? signals : logical).map { $0.fraction(live[$0.source] ?? []) }.max() ?? 0
    }
    func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "GameSir-Registration-"+(input.readers.first?.info.vidPID.replacingOccurrences(of:":",with:"_") ?? "GC")+".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let report = Report(model:model,mode:mode,interfaces:input.readers.map(\.info),packetCounts:input.counts,
            systemName:input.controller?.vendorName,logicalByteLayout:input.layout,trials:trials,diagnostics:recent,notes:notes)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(report).write(to:url,options:.atomic)
            status = "已保存 "+url.lastPathComponent
        } catch { status = error.localizedDescription }
    }
}
