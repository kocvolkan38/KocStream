import Foundation
import CoreGraphics
import CoreImage
import CoreMedia
import ScreenCaptureKit
import ImageIO

final class ScreenCaptureEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private var stream: SCStream?
    private let videoQueue = DispatchQueue(label: "com.volkankoc.kocstream.sc.video", qos: .userInteractive)
    private let encodeLock = NSLock()
    private var isEncodingFrame = false

    private let ciContext: CIContext = {
        CIContext(options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: false
        ])
    }()
    private let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private var jpegQuality: CGFloat = 0.78
    private var onVideoFrame: (@Sendable (Data) -> Void)?
    private var onError: (@Sendable (String, Bool) -> Void)?
    private var hasReadyClients: (@Sendable () -> Bool)?

    func setQuality(_ quality: CGFloat) {
        encodeLock.lock()
        jpegQuality = min(max(quality, 0.45), 0.99)
        encodeLock.unlock()
    }

    func start(
        displayID: CGDirectDisplayID,
        width: Int,
        height: Int,
        fps: Int,
        captureCursor: Bool,
        quality: CGFloat,
        hasReadyClients: @escaping @Sendable () -> Bool,
        onVideoFrame: @escaping @Sendable (Data) -> Void,
        onError: @escaping @Sendable (String, Bool) -> Void
    ) {
        setQuality(quality)
        self.hasReadyClients = hasReadyClients
        self.onVideoFrame = onVideoFrame
        self.onError = onError

        Task {
            await self.startAsync(
                displayID: displayID,
                width: width,
                height: height,
                fps: fps,
                captureCursor: captureCursor
            )
        }
    }

    func updateLiveConfig(width: Int, height: Int, fps: Int, captureCursor: Bool, quality: CGFloat) {
        setQuality(quality)
        guard let activeStream = stream else { return }
        let config = makeStreamConfig(width: width, height: height, fps: fps, captureCursor: captureCursor)
        Task {
            try? await activeStream.updateConfiguration(config)
        }
    }

    func stop() {
        let current = stream
        stream = nil
        onVideoFrame = nil
        if let current {
            Task {
                try? await current.stopCapture()
            }
        }
    }

    private func makeStreamConfig(width: Int, height: Int, fps: Int, captureCursor: Bool) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(fps, 1)))
        config.showsCursor = captureCursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.scalesToFit = true
        config.queueDepth = 3
        config.capturesAudio = false
        return config
    }

    private func startAsync(
        displayID: CGDirectDisplayID,
        width: Int,
        height: Int,
        fps: Int,
        captureCursor: Bool
    ) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let targetDisplay = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                onError?("Yakalanacak ekran bulunamadı.", false)
                return
            }

            let filter = SCContentFilter(display: targetDisplay, excludingWindows: [])
            let config = makeStreamConfig(width: width, height: height, fps: fps, captureCursor: captureCursor)

            let scStream = SCStream(filter: filter, configuration: config, delegate: self)
            try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
            try await scStream.startCapture()
            self.stream = scStream
        } catch {
            let msg = error.localizedDescription
            let lower = msg.lowercased()
            let isPerm = lower.contains("declined") || lower.contains("permission") || lower.contains("denied") || lower.contains("tcc") || lower.contains("not authorized")
            onError?(isPerm ? "Ekran Kaydı izni gerekli." : "Ekran yakalama hatası: \(msg)", isPerm)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        guard self.stream === stream else { return }
        let msg = error.localizedDescription
        let lower = msg.lowercased()
        let isPerm = lower.contains("declined") || lower.contains("permission") || lower.contains("denied")
        onError?("Yayın kesildi: \(msg)", isPerm)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard hasReadyClients?() == true else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let statusRaw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete {
            return
        }

        encodeLock.lock()
        if isEncodingFrame {
            encodeLock.unlock()
            return
        }
        isEncodingFrame = true
        let quality = jpegQuality
        encodeLock.unlock()

        defer {
            encodeLock.lock()
            isEncodingFrame = false
            encodeLock.unlock()
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let options: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: quality
        ]
        guard let jpegData = ciContext.jpegRepresentation(of: ciImage, colorSpace: srgbColorSpace, options: options) else {
            return
        }

        onVideoFrame?(jpegData)
    }
}
