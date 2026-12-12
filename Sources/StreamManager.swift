import Foundation
import AppKit
import CoreGraphics
import ServiceManagement

enum QualityPreset: Int, CaseIterable, Identifiable {
    case low = 68
    case medium = 82
    case high = 92
    case ultra = 98

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .low: return "Düşük"
        case .medium: return "Orta"
        case .high: return "İyi"
        case .ultra: return "Max"
        }
    }
    var jpegFactor: CGFloat {
        CGFloat(rawValue) / 100.0
    }
}

@MainActor
final class StreamManager: ObservableObject {
    static let fpsOptions = [15, 24, 30, 60]

    @Published var isRunning = false
    @Published var connectedClients = 0
    @Published var localIP: String = LocalNetworkHelper.localIPAddress()
    @Published var lastError: String?
    @Published var isPermissionError = false
    @Published var isAccessibilityError = false
    @Published var isAccessibilityTrusted = InputController.isAccessibilityTrusted()
    @Published var showQR = false
    @Published var showAdvanced = false
    @Published var copiedFeedback = false
    @Published var httpPortText = "8080"
    @Published var wsPortText = "8082"
    @Published var tabletIsPortrait = false

    @Published var arrangementMode: DisplayArrangementMode {
        didSet {
            UserDefaults.standard.set(arrangementMode.rawValue, forKey: "arrangementMode")
            reconfigureDisplayAndCapture(rebuildDisplay: true)
        }
    }
    @Published var displayPosition: DisplayPosition {
        didSet {
            UserDefaults.standard.set(displayPosition.rawValue, forKey: "displayPosition")
            if isRunning && arrangementMode == .extend {
                virtualDisplay.applyPosition(displayPosition)
            }
        }
    }
    @Published var aspectRatio: AspectRatioPreset {
        didSet {
            UserDefaults.standard.set(aspectRatio.rawValue, forKey: "aspectRatio")
            if selectedResolutionIndex >= aspectRatio.resolutions.count {
                selectedResolutionIndex = aspectRatio.defaultResolutionIndex
            } else {
                reconfigureDisplayAndCapture(rebuildDisplay: arrangementMode == .extend)
            }
        }
    }
    @Published var selectedResolutionIndex: Int {
        didSet {
            UserDefaults.standard.set(selectedResolutionIndex, forKey: "selectedResolutionIndex")
            reconfigureDisplayAndCapture(rebuildDisplay: arrangementMode == .extend)
        }
    }
    @Published var orientationMode: OrientationMode {
        didSet {
            UserDefaults.standard.set(orientationMode.rawValue, forKey: "orientationMode")
            reconfigureDisplayAndCapture(rebuildDisplay: arrangementMode == .extend)
        }
    }
    @Published var fps: Int {
        didSet {
            UserDefaults.standard.set(fps, forKey: "fps")
            applyLiveCaptureSettings()
        }
    }
    @Published var quality: QualityPreset {
        didSet {
            UserDefaults.standard.set(quality.rawValue, forKey: "qualityPreset")
            captureEngine.setQuality(quality.jpegFactor)
        }
    }
    @Published var captureCursor: Bool {
        didSet {
            UserDefaults.standard.set(captureCursor, forKey: "captureCursor")
            applyLiveCaptureSettings()
        }
    }
    @Published var touchControlEnabled: Bool {
        didSet {
            UserDefaults.standard.set(touchControlEnabled, forKey: "touchControlEnabled")
            refreshAccessibilityStatus()
        }
    }
    @Published var httpPort: Int {
        didSet {
            UserDefaults.standard.set(httpPort, forKey: "httpPort")
        }
    }
    @Published var wsPort: Int {
        didSet {
            UserDefaults.standard.set(wsPort, forKey: "wsPort")
        }
    }
    @Published var autoStartStream: Bool {
        didSet {
            UserDefaults.standard.set(autoStartStream, forKey: "autoStartStream")
        }
    }
    @Published var launchAtLogin: Bool = false

    private let virtualDisplay = VirtualDisplayManager()
    private let captureEngine = ScreenCaptureEngine()
    private let inputController = InputController()
    private var activeDisplayID: CGDirectDisplayID = CGMainDisplayID()
    private var httpServer: HTTPServer?
    private var wsServer: WebSocketBroadcastServer?
    private var launchGeneration = 0

    var streamURL: String {
        "http://\(localIP):\(httpPort)"
    }

    var effectivePortrait: Bool {
        switch orientationMode {
        case .auto: return tabletIsPortrait
        case .landscape: return false
        case .portrait: return true
        }
    }

    var availableResolutions: [ResolutionPreset] {
        aspectRatio.resolutions
    }

    var activeResolutionPreset: ResolutionPreset {
        let list = aspectRatio.resolutions
        let idx = min(max(0, selectedResolutionIndex), list.count - 1)
        return list[idx]
    }

    var activeDimensions: (width: Int, height: Int) {
        activeResolutionPreset.dimensions(portrait: effectivePortrait)
    }

    var activeResolutionLabel: String {
        let dims = activeDimensions
        return "\(dims.width)×\(dims.height)"
    }

    init() {
        let defaults = UserDefaults.standard
        let savedAspect = AspectRatioPreset(rawValue: defaults.string(forKey: "aspectRatio") ?? "") ?? .ratio16x9
        self.arrangementMode = DisplayArrangementMode(rawValue: defaults.string(forKey: "arrangementMode") ?? "") ?? .extend
        self.displayPosition = DisplayPosition(rawValue: defaults.string(forKey: "displayPosition") ?? "") ?? .right
        self.aspectRatio = savedAspect
        if defaults.object(forKey: "selectedResolutionIndex") != nil {
            let idx = defaults.integer(forKey: "selectedResolutionIndex")
            self.selectedResolutionIndex = min(max(0, idx), savedAspect.resolutions.count - 1)
        } else {
            self.selectedResolutionIndex = savedAspect.defaultResolutionIndex
        }
        self.orientationMode = OrientationMode(rawValue: defaults.string(forKey: "orientationMode") ?? "") ?? .auto

        let savedFps = defaults.integer(forKey: "fps")
        self.fps = StreamManager.fpsOptions.contains(savedFps) ? savedFps : 30

        let savedQuality = defaults.integer(forKey: "qualityPreset")
        self.quality = QualityPreset(rawValue: savedQuality) ?? .high

        self.captureCursor = defaults.object(forKey: "captureCursor") == nil ? true : defaults.bool(forKey: "captureCursor")
        self.touchControlEnabled = defaults.object(forKey: "touchControlEnabled") == nil ? true : defaults.bool(forKey: "touchControlEnabled")

        let savedHTTP = defaults.integer(forKey: "httpPort")
        let initialHTTP = savedHTTP > 0 ? savedHTTP : 8080
        self.httpPort = initialHTTP
        let savedWS = defaults.integer(forKey: "wsPort")
        let initialWS = savedWS > 0 ? savedWS : 8082
        self.wsPort = initialWS
        self.httpPortText = "\(initialHTTP)"
        self.wsPortText = "\(initialWS)"
        self.autoStartStream = defaults.bool(forKey: "autoStartStream")
        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        if self.autoStartStream {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.start()
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            setError("Açılışta başlatma ayarlanamadı: \(error.localizedDescription)", isPermission: false)
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func refreshIP() {
        localIP = LocalNetworkHelper.localIPAddress()
        refreshAccessibilityStatus()
    }

    func refreshAccessibilityStatus() {
        isAccessibilityTrusted = InputController.isAccessibilityTrusted()
        if isAccessibilityTrusted && isAccessibilityError {
            clearError()
        }
    }

    func requestAccessibilityPermission() {
        InputController.promptAccessibilityIfNeeded()
        openAccessibilitySettings()
    }

    func toggle() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning else { return }
        clearError()
        refreshIP()

        let ws = WebSocketBroadcastServer(
            onClientCountChange: { [weak self] count in
                DispatchQueue.main.async {
                    self?.connectedClients = count
                }
            },
            onOrientationReport: { [weak self] isPortrait in
                DispatchQueue.main.async {
                    self?.handleTabletOrientation(isPortrait)
                }
            },
            onTouchInput: { [weak self] event in
                DispatchQueue.main.async {
                    self?.handleTouchInput(event)
                }
            }
        )
        let http = HTTPServer(wsPort: wsPort) { [weak self] isPortrait in
            DispatchQueue.main.async {
                self?.handleTabletOrientation(isPortrait)
            }
        }

        do {
            try ws.start(port: wsPort) { [weak self] err in
                DispatchQueue.main.async { self?.setError(err, isPermission: false) }
            }
            try http.start(port: httpPort) { [weak self] err in
                DispatchQueue.main.async { self?.setError(err, isPermission: false) }
            }
        } catch {
            ws.stop()
            http.stop()
            setError(error.localizedDescription, isPermission: false)
            return
        }

        self.wsServer = ws
        self.httpServer = http
        self.isRunning = true

        setupDisplayAndStartCapture(rebuildDisplay: arrangementMode == .extend)
    }

    func stop() {
        launchGeneration += 1
        captureEngine.stop()
        virtualDisplay.destroy()
        httpServer?.stop()
        httpServer = nil
        wsServer?.stop()
        wsServer = nil
        isRunning = false
        connectedClients = 0
    }

    func restartServersAndStream() {
        guard isRunning else { return }
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.start()
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func handleTouchInput(_ event: TouchInputEvent) {
        guard isRunning && touchControlEnabled else { return }
        let ok = inputController.handle(event, on: activeDisplayID)
        if !ok && !isAccessibilityError {
            lastError = "Dokunmatik kontrol (mouse) için Erişilebilirlik izni gerekli."
            isPermissionError = false
            isAccessibilityError = true
        } else if ok && isAccessibilityError {
            clearError()
        }
    }

    private func handleTabletOrientation(_ isPortrait: Bool) {
        guard tabletIsPortrait != isPortrait else { return }
        tabletIsPortrait = isPortrait
        if isRunning && orientationMode == .auto {
            reconfigureDisplayAndCapture(rebuildDisplay: arrangementMode == .extend)
        }
    }

    private func applyLiveCaptureSettings() {
        guard isRunning else { return }
        let dims = activeDimensions
        captureEngine.updateLiveConfig(
            width: dims.width,
            height: dims.height,
            fps: fps,
            captureCursor: captureCursor,
            quality: quality.jpegFactor
        )
    }

    private func reconfigureDisplayAndCapture(rebuildDisplay: Bool) {
        guard isRunning else { return }
        setupDisplayAndStartCapture(rebuildDisplay: rebuildDisplay)
    }

    private func setupDisplayAndStartCapture(rebuildDisplay: Bool) {
        launchGeneration += 1
        let gen = launchGeneration
        clearError()
        captureEngine.stop()

        let dims = activeDimensions

        if arrangementMode == .extend {
            if rebuildDisplay || !virtualDisplay.isActive {
                // Clean 150ms tear-down gap so WindowServer registers the new portrait/landscape geometry cleanly
                virtualDisplay.destroy()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self, self.isRunning, self.launchGeneration == gen else { return }
                    guard let newID = self.virtualDisplay.createOrUpdate(
                        width: dims.width,
                        height: dims.height,
                        refreshRate: Double(max(self.fps, 30)),
                        position: self.displayPosition
                    ) else {
                        self.setError("Sanal ekran oluşturulamadı. 'Yinele' moduna geçebilirsiniz.", isPermission: false)
                        return
                    }
                    // Wait briefly for ScreenCaptureKit to see the newly registered virtual display
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                        guard let self, self.isRunning, self.launchGeneration == gen else { return }
                        self.virtualDisplay.applyPosition(self.displayPosition)
                        self.startCaptureOnDisplay(displayID: newID, dims: dims, generation: gen)
                    }
                }
            } else if let existingID = virtualDisplay.displayID {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                    guard let self, self.isRunning, self.launchGeneration == gen else { return }
                    self.startCaptureOnDisplay(displayID: existingID, dims: dims, generation: gen)
                }
            }
        } else {
            virtualDisplay.destroy()
            let mainID = CGMainDisplayID()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.isRunning, self.launchGeneration == gen else { return }
                self.startCaptureOnDisplay(displayID: mainID, dims: dims, generation: gen)
            }
        }
    }

    private func startCaptureOnDisplay(displayID: CGDirectDisplayID, dims: (width: Int, height: Int), generation gen: Int) {
        guard let ws = wsServer else { return }
        self.activeDisplayID = displayID
        captureEngine.start(
            displayID: displayID,
            width: dims.width,
            height: dims.height,
            fps: fps,
            captureCursor: captureCursor,
            quality: quality.jpegFactor,
            hasReadyClients: { [weak ws] in
                ws?.hasClients ?? false
            },
            onVideoFrame: { [weak ws] jpegData in
                ws?.broadcastVideoFrame(jpegData)
            },
            onError: { [weak self] msg, isPerm in
                DispatchQueue.main.async {
                    guard let self, self.launchGeneration == gen else { return }
                    self.setError(msg, isPermission: isPerm)
                }
            }
        )
    }

    private func setError(_ message: String, isPermission: Bool) {
        lastError = message
        isPermissionError = isPermission
        isAccessibilityError = false
    }

    private func clearError() {
        lastError = nil
        isPermissionError = false
        isAccessibilityError = false
    }
}
