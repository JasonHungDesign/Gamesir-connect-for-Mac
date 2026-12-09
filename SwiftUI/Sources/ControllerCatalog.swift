import Foundation

/// Enumeration candidates from Windows. Protocol support requires a verified handshake.
enum ControllerCatalog {
    struct Identity: Decodable {
        let model: String
        let name: String
        let vendorID: Int
        let productID: Int
        let usagePage: Int?
        let gamepadUsagePage: Int?
        let deviceTypeID: Int?
        let themeID: Int?
        let mode: String?
        let assetsFolder: String?
    }

    private struct Catalog: Decodable {
        let identities: [Identity]
    }

    static let identities: [Identity] = {
        guard let url = Bundle.main.url(forResource: "controller-identities", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return [] }
        return catalog.identities
    }()

    static func matches(_ device: HIDDescriptor) -> [Identity] {
        identities.filter { $0.vendorID == device.vendorID && $0.productID == device.productID }
    }

    static func name(for device: HIDDescriptor) -> String? {
        let names = Set(matches(device).map(\.name)).sorted()
        return names.isEmpty ? nil : names.joined(separator: " / ")
    }
}
