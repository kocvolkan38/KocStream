import Foundation
import CoreGraphics

enum DisplayArrangementMode: String, CaseIterable, Identifiable {
    case extend = "extend"
    case mirror = "mirror"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .extend: return "Uzat (2. Ekran)"
        case .mirror: return "Yinele (Aynala)"
        }
    }
}

enum DisplayPosition: String, CaseIterable, Identifiable {
    case left = "left"
    case right = "right"
    case top = "top"
    case bottom = "bottom"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .left: return "Sol"
        case .right: return "Sağ"
        case .top: return "Üst"
        case .bottom: return "Alt"
        }
    }
}

struct ResolutionPreset: Identifiable, Hashable {
    let width: Int
    let height: Int
    let tag: String?

    var id: String { "\(width)x\(height)" }

    func dimensions(portrait: Bool) -> (width: Int, height: Int) {
        portrait ? (height, width) : (width, height)
    }

    func label(portrait: Bool) -> String {
        let d = dimensions(portrait: portrait)
        if let tag {
            return "\(d.width)×\(d.height) (\(tag))"
        }
        return "\(d.width)×\(d.height)"
    }
}

enum AspectRatioPreset: String, CaseIterable, Identifiable {
    case ratio16x9 = "16:9"
    case ratio16x10 = "16:10"
    case ratio4x3 = "4:3"
    case ratio3x2 = "3:2"

    var id: String { rawValue }

    var resolutions: [ResolutionPreset] {
        switch self {
        case .ratio16x9:
            return [
                ResolutionPreset(width: 1280, height: 720, tag: "HD"),
                ResolutionPreset(width: 1600, height: 900, tag: nil),
                ResolutionPreset(width: 1920, height: 1080, tag: "FHD"),
                ResolutionPreset(width: 2560, height: 1440, tag: "2K")
            ]
        case .ratio16x10:
            return [
                ResolutionPreset(width: 1280, height: 800, tag: nil),
                ResolutionPreset(width: 1440, height: 900, tag: nil),
                ResolutionPreset(width: 1920, height: 1200, tag: "WUXGA"),
                ResolutionPreset(width: 2560, height: 1600, tag: "2K")
            ]
        case .ratio4x3:
            return [
                ResolutionPreset(width: 1024, height: 768, tag: nil),
                ResolutionPreset(width: 1280, height: 960, tag: nil),
                ResolutionPreset(width: 1600, height: 1200, tag: "UXGA"),
                ResolutionPreset(width: 2048, height: 1536, tag: "Retina")
            ]
        case .ratio3x2:
            return [
                ResolutionPreset(width: 1200, height: 800, tag: nil),
                ResolutionPreset(width: 1440, height: 960, tag: nil),
                ResolutionPreset(width: 1800, height: 1200, tag: nil),
                ResolutionPreset(width: 2160, height: 1440, tag: "2K")
            ]
        }
    }

    var defaultResolutionIndex: Int { 2 }
}

enum OrientationMode: String, CaseIterable, Identifiable {
    case auto = "auto"
    case landscape = "landscape"
    case portrait = "portrait"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Oto"
        case .landscape: return "Yatay"
        case .portrait: return "Dikey"
        }
    }
}

@MainActor
final class VirtualDisplayManager {
    private var virtualDisplay: CGVirtualDisplay?
    private let queue = DispatchQueue(label: "com.volkankoc.kocstream.virtualdisplay")

    var displayID: CGDirectDisplayID? {
        guard let id = virtualDisplay?.displayID, id != 0 else { return nil }
        return id
    }

    var isActive: Bool {
        displayID != nil
    }

    @discardableResult
    func createOrUpdate(width: Int, height: Int, refreshRate: Double = 60.0, position: DisplayPosition) -> CGDirectDisplayID? {
        destroy()

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.name = "KocStream Tablet"
        descriptor.maxPixelsWide = UInt32(width)
        descriptor.maxPixelsHigh = UInt32(height)
        descriptor.sizeInMillimeters = CGSize(width: Double(width) * 0.2645, height: Double(height) * 0.2645)
        descriptor.productID = 0x5453
        descriptor.vendorID = 0x4B43
        // Unique serial per resolution so macOS never reuses stale scaling preferences across resolution switches
        descriptor.serialNum = UInt32(((width & 0xFFFF) << 16) | (height & 0xFFFF))
        descriptor.queue = queue

        guard let display = CGVirtualDisplay(descriptor: descriptor) else {
            return nil
        }

        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 0
        let mode = CGVirtualDisplayMode(width: UInt(width), height: UInt(height), refreshRate: refreshRate)
        settings.modes = [mode]

        guard display.apply(settings) else {
            return nil
        }

        self.virtualDisplay = display
        let newID = display.displayID

        // Explicitly force exact 1:1 logical mode (macOS defaults >=1920 virtual displays to half logical size otherwise)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, self.displayID == newID else { return }
            self.enforceLogicalResolution(displayID: newID, width: width, height: height)
            self.applyPosition(position)
        }

        return newID
    }

    private func enforceLogicalResolution(displayID: CGDirectDisplayID, width: Int, height: Int) {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let allModes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else { return }
        if let exact = allModes.first(where: { $0.width == width && $0.height == height && $0.pixelWidth == width && $0.pixelHeight == height })
            ?? allModes.first(where: { $0.width == width && $0.height == height }) {
            CGDisplaySetDisplayMode(displayID, exact, nil)
        }
    }

    func applyPosition(_ position: DisplayPosition) {
        guard let vID = displayID else { return }
        let mainID = CGMainDisplayID()
        guard vID != mainID else { return }

        let mainBounds = CGDisplayBounds(mainID)
        let virtBounds = CGDisplayBounds(vID)
        guard virtBounds.width > 0, virtBounds.height > 0 else { return }

        let targetX: Int32
        let targetY: Int32

        switch position {
        case .right:
            targetX = Int32(mainBounds.maxX)
            targetY = Int32(mainBounds.minY + (mainBounds.height - virtBounds.height) / 2.0)
        case .left:
            targetX = Int32(mainBounds.minX - virtBounds.width)
            targetY = Int32(mainBounds.minY + (mainBounds.height - virtBounds.height) / 2.0)
        case .top:
            targetX = Int32(mainBounds.minX + (mainBounds.width - virtBounds.width) / 2.0)
            targetY = Int32(mainBounds.minY - virtBounds.height)
        case .bottom:
            targetX = Int32(mainBounds.minX + (mainBounds.width - virtBounds.width) / 2.0)
            targetY = Int32(mainBounds.maxY)
        }

        var config: CGDisplayConfigRef?
        if CGBeginDisplayConfiguration(&config) == .success, let cfg = config {
            CGConfigureDisplayOrigin(cfg, vID, targetX, targetY)
            CGCompleteDisplayConfiguration(cfg, .forSession)
        }
    }

    func captureScreenOrderIndex() -> Int? {
        guard let vID = displayID else { return nil }
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        return displays.firstIndex(of: vID)
    }

    func destroy() {
        virtualDisplay = nil
    }
}
