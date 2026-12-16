import Foundation

struct Prompt: Identifiable {
    let id: String
    var stick: Bool { id.contains("摇杆") }
    var analog: Bool { id.contains("摇杆") || id == "LT" || id == "RT" }
    var action: String {
        if id.contains("摇杆") { return "将" + id + "推到底并保持" }
        return "按住 " + id + (analog ? " 到底" : "")
    }
    static let all = ["A","B","X","Y","方向上","方向下","方向左","方向右","LB","RB","LT","RT",
        "左摇杆","右摇杆",
        "L3","R3","View (−)","Menu (+)","截图","Home","M","L4","R4"].map { Prompt(id:$0) }
}

struct Frame: Codable {
    let ms: Int
    let bytes: [UInt8]
}
typealias Samples = [String:[Frame]]

struct Signal: Codable {
    let source: String
    let offset, width, mask, neutral, pressed: Int
    let format: String
    func value(_ b: [UInt8]) -> Int? {
        guard offset + width <= b.count else { return nil }
        let v = Int(b[offset]) | (width == 2 ? Int(b[offset+1]) << 8 : 0)
        return v & mask
    }
    func fraction(_ b: [UInt8]) -> Double {
        guard let v = value(b) else { return 0 }
        if format == "bits" { return v == pressed ? 1 : 0 }
        return min(1,max(0,Double(v-neutral)/Double(pressed-neutral)))
    }
}

struct Trial: Codable {
    let key: String
    let outcome: String
    let samples: [Samples]
    let candidates: [Signal]
    var stick: StickCapture? = nil
    var levels: Int? = nil
}

// Five stable windows: neutral, held, released, held again, released again.
func learn(_ windows: [Samples], analog: Bool) -> [Signal] {
    guard windows.count == 5 else { return [] }
    var found: [Signal] = []
    for source in windows[0].keys.sorted() {
        let groups = windows.map { $0[source] ?? [] }
        guard let size = groups[0].first?.bytes.count,
              groups.allSatisfy({ $0.count >= 3 && $0.allSatisfy { $0.bytes.count == size } }) else { continue }
        let rest = (groups[0]+groups[2]+groups[4]).map(\.bytes)
        let held = (groups[1]+groups[3]).map(\.bytes)
        let logical = source == "GameController"
        for i in 0..<size {
            let a = Int(rest[0][i]), b = Int(held[0][i])
            var bits = a ^ b
            for f in rest { bits &= ~(a ^ Int(f[i])) }
            for f in held { bits &= ~(b ^ Int(f[i])) }
            if logical && !analog && abs(a-b) < 100 { continue }
            if analog {
                var detected = false
                for width in [1,2] where i+width <= size && !(logical && width == 2) {
                    func read(_ bytes: [UInt8]) -> Int {
                        Int(bytes[i]) + (width == 2 ? Int(bytes[i+1])*256 : 0)
                    }
                    let x = rest.map(read), y = held.map(read)
                    let lo = x.reduce(0,+)/x.count, hi = y.reduce(0,+)/y.count
                    let span = abs(hi-lo)
                    guard span >= (width == 1 ? 16 : 256),
                          x.max()! - x.min()! <= max(4,span/7),
                          y.max()! - y.min()! <= max(6,span/5) else { continue }
                    if width == 2 && Set((rest+held).map { $0[i] }).count < 2 { continue }
                    found.append(Signal(source:source,offset:i,width:width,mask:width == 1 ? 255 : 65535,
                                        neutral:lo,pressed:hi,format:width == 1 ? "u8" : "u16le"))
                    detected = true
                }
                if detected { continue }
            }
            if bits != 0 {
                // Match the complete hat value so diagonals or other directions do not
                // automatically count as the learned direction.
                if (a & 15 == 8 || a & 15 == 15) && b & 15 < 8 &&
                   rest.allSatisfy({ Int($0[i]) & 15 == a & 15 }) &&
                   held.allSatisfy({ Int($0[i]) & 15 == b & 15 }) { bits |= 15 }
                found.append(Signal(source:source,offset:i,width:1,mask:bits,neutral:a & bits,pressed:b & bits,format:"bits"))
            }
        }
    }
    return found
}

func selfTest() {
    func frames(_ values:[Int]) -> [Samples] {
        values.map { v in ["hid": (0..<10).map { Frame(ms:$0,bytes:[UInt8(v),UInt8($0),UInt8(127+$0%2)]) }] }
    }
    let good = learn(frames([0,16,0,16,0]),analog:false)
    precondition(good.count == 1 && good[0].mask == 16 && good[0].fraction([16]) == 1)
    precondition(learn(frames([0,16,0,32,0]),analog:false).isEmpty)
    precondition(learn(frames([0,16,0,16,16]),analog:false).isEmpty)
    precondition(learn(frames([128,1,128,1,128]),analog:true).first?.pressed == 1)
    precondition(learn([],analog:false).isEmpty)
    let up = learn(frames([8,0,8,0,8]),analog:false)
    precondition(up.count == 1 && up[0].fraction([2]) == 0 && up[0].fraction([0]) == 1)
    let trial = Trial(key:"A",outcome:"candidate",samples:frames([0,16,0,16,0]),candidates:good)
    let report = Report(model:"fixture",mode:"USB",interfaces:[],packetCounts:[],systemName:nil,
                        logicalByteLayout:[],trials:[trial],diagnostics:[:],notes:"")
    let data = try! JSONEncoder().encode(report)
    let parsed = try! JSONSerialization.jsonObject(with:data) as! [String:Any]
    precondition((parsed["trials"] as? [Any])?.count == 1)
    precondition(CapturePolicy.vendorUSB("USB",page:0xff7a,newlyAttached:true))
    precondition(!CapturePolicy.vendorUSB("USB",page:0xff7a,newlyAttached:false))
    precondition(!CapturePolicy.vendorUSB("Bluetooth",page:0xff7a,newlyAttached:true))
    precondition(!CapturePolicy.vendorUSB("USB",page:1,newlyAttached:true))
    precondition(CapturePolicy.sensitive(page:7,usage:4) && CapturePolicy.sensitive(page:1,usage:2))
    print("PASS vendor USB isolation and sensitive usage checks")
    precondition(Set(WiredDevice.all.map(\.id)).count == 17)
    precondition(WiredDevice.match("3537:100F",transport:"Bluetooth") == nil)
    precondition(WiredDevice.match("3537:103E",transport:"USB") == nil)
    for row in WiredDevice.all { precondition(WiredDevice.match(row.id,transport:"USB")?.model == row.model) }
    let center = [UInt8](arrayLiteral:128,128)
    func still(_ pair:[UInt8]) -> Samples { ["hid":Array(repeating:Frame(ms:0,bytes:pair),count:6)] }
    let rest = still(center)
    let windows = [rest,still([255,128]),rest,still([128,0]),rest,rest,rest]
    var ring:[Frame] = []
    for i in 0..<160 {
        let t = Double(i) * Double.pi/40
        let bytes = [UInt8(128+120*cos(t)),UInt8(128+120*sin(t))]
        ring.append(Frame(ms:11000+i*45,bytes:bytes))
    }
    let stick = stickCapture(windows,raw:["hid":ring])
    precondition(stick?.x.signal.offset == 0 && stick?.y.signal.offset == 1)
    precondition(stickCapture(windows,raw:[:]) == nil)
    for row in WiredDevice.all {
        let iface = Interface(name:row.name,vidPID:row.id,transport:"USB",usage:"FF7A:0001",
                              input:64,output:64,feature:0,wired:row,reports:USBReports(),metadataOnly:false)
        if row.model == "T4N2" {
            precondition(iface.subscription(true)?.1.prefix(5) == [243,1,5,2,251])
            precondition(iface.subscription(false)?.1.count == 64)
        } else { precondition(iface.subscription(true) == nil) }
    }
    print("PASS wired catalog, reject receiver/Bluetooth, stick axes and circle")
    print("PASS hat directions, JSON export")
    print("PASS repeat, noise, mismatch, release, analog, empty")
}
