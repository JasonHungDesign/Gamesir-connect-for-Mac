import Foundation

/// Model identity, artwork and wire family are separate from verified configuration support.
/// A Windows VID/PID match is a candidate, never proof that a Mac configuration channel exists.
enum ControllerAdapter {
    enum WireFamily: String {
        case sapJoy = "SAPJoy native"
        case c3 = "C3 64-byte"
        case profile15 = "0x0F segmented profile"
        case modelSpecific = "model-specific Windows proxy"
    }

    struct Profile {
        let model: String
        let wire: WireFamily
        let windowsProxy: String
        let verified: Bool
    }

    static let profiles: [Profile] = [
        Profile(model: "T4NPro", wire: .sapJoy, windowsProxy: "gl", verified: true),
        Profile(model: "T4N", wire: .c3, windowsProxy: "existing C3 channel / user HID dump", verified: false),
        Profile(model: "T3Pro", wire: .sapJoy, windowsProxy: "ul (separate hardware ID; not Super Nova)", verified: false),
        Profile(model: "C2", wire: .profile15, windowsProxy: "ys / Ro", verified: false),
        Profile(model: "T3Lite", wire: .profile15, windowsProxy: "Ds / Ro (feature subset differs from C2)", verified: false),
        Profile(model: "T4N2", wire: .modelSpecific, windowsProxy: "fd", verified: false),
        Profile(model: "N2S", wire: .modelSpecific, windowsProxy: "hf", verified: false),
        Profile(model: "T3XS", wire: .modelSpecific, windowsProxy: "Mf", verified: false),
        Profile(model: "T3CE", wire: .modelSpecific, windowsProxy: "T_", verified: false),
        Profile(model: "G7ProCE", wire: .modelSpecific, windowsProxy: "Vh", verified: false),
        Profile(model: "K2_8K", wire: .modelSpecific, windowsProxy: "jg", verified: false)
    ]

    static func profile(for model: String) -> Profile? { profiles.first { $0.model == model } }

    /// Shared receiver PIDs and multiple simultaneous controllers must remain unresolved.
    /// Even a unique model may have several color themes; don't pretend the first one is confirmed.
    static func uniqueIdentity(_ identities: [ControllerCatalog.Identity]) -> ControllerCatalog.Identity? {
        guard Set(identities.map(\.model)).count == 1,
              Set(identities.map(\.assetsFolder)).count == 1 else { return nil }
        return identities.first
    }

    static func diagnosticCandidates(for device: HIDDescriptor) -> [[String: Any]] {
        ControllerCatalog.matches(device).map { identity in
            let profile = profile(for: identity.model)
            return ["model": identity.model, "name": identity.name,
                    "wireFamily": profile?.wire.rawValue ?? "unclassified",
                    "windowsProxy": profile?.windowsProxy ?? "unknown",
                    "assetsFolder": identity.assetsFolder ?? "",
                    "mode": identity.mode ?? "unknown",
                    "deviceTypeID": identity.deviceTypeID.map { $0 as Any } ?? NSNull(),
                    "themeID": identity.themeID.map { $0 as Any } ?? NSNull(),
                    "status": "candidate; requires interface handshake and hardware verification"]
        }
    }
}

/// Ro command builder extracted from Windows 1.14.5 for C2 / T3Lite.
/// Not a C3 frame: offsets are big-endian and each chunk has a six-byte header.
/// This codec is deliberately not attached to a HID session until report ID and ACK routing
/// are verified on Mac hardware. It cannot reset, save, calibrate or update firmware.
enum SegmentedProfileCodec {
    static let chunkSize = 58
    static let firmwareQuery: [UInt8] = [15, 9]
    static let currentProfileQuery: [UInt8] = [15, 11]

    static func readRequests(profile: UInt8, length: Int, offset: Int = 0) -> [[UInt8]]? {
        guard length > 0, offset >= 0, offset <= 65535,
              length <= 65536 - offset else { return nil }
        return stride(from: 0, to: length, by: chunkSize).map { start in
            let position = offset + start
            return [15, 4, profile, UInt8(position >> 8), UInt8(position & 255),
                    UInt8(min(chunkSize, length - start))]
        }
    }

    /// Preserve every unedited byte; caller must supply a completely read original payload.
    static func writeRequests(profile: UInt8, original: [UInt8],
                              replacements: [Int: UInt8]) -> [[UInt8]]? {
        guard !original.isEmpty, original.count <= 65536,
              replacements.keys.allSatisfy({ original.indices.contains($0) }) else { return nil }
        var bytes = original
        for (index, value) in replacements { bytes[index] = value }
        return stride(from: 0, to: bytes.count, by: chunkSize).map { start in
            let count = min(chunkSize, bytes.count - start)
            var packet: [UInt8] = [15, 3, profile, UInt8(start >> 8), UInt8(start & 255), UInt8(count)]
            packet.append(contentsOf: bytes[start..<(start + count)])
            packet.append(contentsOf: repeatElement(0, count: 64 - packet.count))
            return packet
        }
    }
}
