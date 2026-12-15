import AppKit
import IOKit.hid
import UniformTypeIdentifiers

@MainActor
enum HIDDiagnosticExport {
    static func save(_ device: HIDDescriptor, model: AppModel) {
        let descriptor = IOHIDDeviceGetProperty(device.device, kIOHIDReportDescriptorKey as CFString) as? Data
        let report: [String: Any] = [
            "schemaVersion": 2,
            "connection": [
                "connected": model.connected,
                "inputMonitoringRequired": model.needsInputMonitoring,
                "inputMonitoringAccess": Int(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue),
                "failures": model.diagnostics.filter { $0.hasPrefix("×") }
            ] as [String: Any],
            "candidateModels": Array(Set(ControllerCatalog.matches(device).map(\.model))).sorted(),
            "adapterCandidates": ControllerAdapter.diagnosticCandidates(for: device),
            "appVersion": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            "device": [
                "product": device.product,
                "vendorID": device.vendorID,
                "productID": device.productID,
                "transport": device.transport,
                "usagePage": device.usagePage,
                "usage": device.usage,
                "maxInputBytes": device.maxIn,
                "maxOutputBytes": device.maxOut,
                "maxFeatureBytes": device.maxFeature,
                "reports": device.reportLayout,
                "reportDescriptorBase64": descriptor?.base64EncodedString() ?? ""
            ],
            "contributorNotes": [
                "model": "",
                "firmwareVersion": "",
                "connectionMode": "",
                "featuresToAdapt": ""
            ]
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "GameSir-HID-\(device.idString).json"
            panel.message = "导出所选接口的 HID 描述信息和空白适配说明表。请检查文件并补充型号、固件及连接模式，再附到 GitHub Issue"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
