import AVFoundation
import UIKit

struct CameraInfo {
    let lens: String
    let position: String
    let megapixels: Int?
    let aperture: Float
    let focalLength: Float?

    /// e.g. "Back · 48 MP · f/1.78"
    var summary: String {
        var parts = [position]
        if let megapixels { parts.append("\(megapixels) MP") }
        if aperture > 0 { parts.append(String(format: "f/%.3g", aperture)) }
        if let focalLength { parts.append("\(Int(focalLength.rounded())) mm") }
        return parts.joined(separator: " · ")
    }

    /// Reads what iOS reports for each camera. This doesn't open a camera or need permission.
    static func all() -> [CameraInfo] {
        let lenses: [(type: AVCaptureDevice.DeviceType, name: String)] = [
            (.builtInUltraWideCamera, "Ultra Wide"),
            (.builtInWideAngleCamera, "Wide"),
            (.builtInTelephotoCamera, "Telephoto"),
            (.builtInTrueDepthCamera, "TrueDepth (Face ID)")
        ]
        return lenses.flatMap { lens in
            AVCaptureDevice.DiscoverySession(deviceTypes: [lens.type], mediaType: .video, position: .unspecified)
                .devices.map { CameraInfo(device: $0, lens: lens.name) }
        }
    }

    private init(device: AVCaptureDevice, lens: String) {
        self.lens = lens
        switch device.position {
        case .back: position = "Back"
        case .front: position = "Front"
        default: position = "Unspecified"
        }
        let pixels = device.formats.flatMap(\.supportedMaxPhotoDimensions).map { Int($0.width) * Int($0.height) }.max() ?? 0
        megapixels = pixels >= 1_000_000 ? pixels / 1_000_000 : nil
        aperture = device.lensAperture
        focalLength = Self.focalLength(of: device)
    }

    private static func focalLength(of device: AVCaptureDevice) -> Float? {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), device.nominalFocalLengthIn35mmFilm > 0 {
            return device.nominalFocalLengthIn35mmFilm
        }
        #endif
        return nil
    }
}

/// Describes this device and matching encyclopedia entries as plain text for the on-device model.
/// Every number comes from iOS or devices.json; the model only has to phrase the answer.
@MainActor
enum DeviceFacts {
    static func currentDevice(catalog: [Device]) -> String {
        let identity = DeviceIdentity.current
        let memory = SystemStats.currentMemory()
        let battery = SystemStats.currentBattery()
        let screen = UIScreen.main
        var lines = [
            "Model: \(identity.marketingName) (\(DeviceIdentity.rawIdentifier))",
            "Chip: \(identity.chip), \(ProcessInfo.processInfo.activeProcessorCount) CPU cores",
            "System: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            String(format: "RAM in use now: %.1f GB of %.1f GB", memory.usedGB, memory.totalGB),
            "Battery now: \(battery.level < 0 ? "unavailable" : "about \(Int((battery.level * 100).rounded()))%"), \(chargingText(battery.state))",
            "Battery health and cycle count: not available to apps",
            "Thermal state now: \(thermalText)",
            "Low Power Mode: \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")",
            "Screen: \(Int(screen.nativeBounds.width)) x \(Int(screen.nativeBounds.height)) pixels, up to \(screen.maximumFramesPerSecond) Hz"
        ]
        if let storage = storageText { lines.append(storage) }

        let cameras = CameraInfo.all()
        for camera in cameras {
            let isMain = camera.position == "Back" && camera.lens == "Wide"
            lines.append("\(isMain ? "Main camera (wide)" : "\(camera.lens) camera"): \(camera.summary)")
        }
        lines.append(cameras.isEmpty ? "Cameras: unavailable" : "Camera sensor manufacturer and part number: not available to apps")

        if let entry = catalog.first(where: { $0.name == identity.marketingName }) {
            lines.append("Official specifications: \(describe(entry))")
        }
        return lines.joined(separator: "\n")
    }

    static func describe(_ device: Device) -> String {
        func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }
        return [
            device.name,
            "released \(device.year)",
            "chip \(device.chip)",
            "RAM \(device.ram)",
            "storage options \(device.storage)",
            "display \(device.display)",
            "battery \(device.battery)",
            "connector \(device.connector)",
            "Face ID \(yesNo(device.faceID))",
            "Touch ID \(yesNo(device.touchID))",
            "Dynamic Island \(yesNo(device.dynamicIsland))",
            "wireless charging \(yesNo(device.wirelessCharging))",
            "Apple Intelligence \(yesNo(device.appleIntelligence))"
        ].joined(separator: "; ")
    }

    private static func chargingText(_ state: UIDevice.BatteryState) -> String {
        switch state {
        case .charging: return "charging"
        case .full: return "fully charged"
        case .unplugged: return "not charging"
        default: return "charging state unknown"
        }
    }

    private static var thermalText: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private static var storageText: String? {
        guard let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let total = attributes[.systemSize] as? NSNumber,
              let free = attributes[.systemFreeSize] as? NSNumber else { return nil }
        // Same units as the Storage tab, so both show the same numbers.
        return String(format: "Storage: %.1f GB free of %.1f GB", free.doubleValue / 1_073_741_824, total.doubleValue / 1_073_741_824)
    }
}
