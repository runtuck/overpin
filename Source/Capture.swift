// The live mirror behind a pin: one ScreenCaptureKit stream of one window (a single-window content filter).
// Frames stay in memory: each one is shown and replaced by the next. Nothing is recorded, saved or sent.

import AppKit
import CoreMedia
import os
@preconcurrency import ScreenCaptureKit

/// What a pin asks of its stream.
struct CaptureSettings: Equatable {
    var crop: UnitRect
    var windowSize: CGSize       // points
    var pixels: (width: Int, height: Int)
    var fps: Int

    static func == (a: CaptureSettings, b: CaptureSettings) -> Bool {
        a.crop == b.crop && a.windowSize == b.windowSize && a.pixels == b.pixels && a.fps == b.fps
    }

    var configuration: SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = pixels.width
        c.height = pixels.height
        c.sourceRect = Crop.sourceRect(crop, windowSize: windowSize)
        c.scalesToFit = true
        c.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = false
        c.capturesAudio = false
        c.queueDepth = 4
        return c
    }
}

@MainActor
final class PinCapture {
    /// A new frame (the pixel buffer is kept by the receiver until the next one, so it isn't reused while shown).
    var onFrame: ((CVPixelBuffer) -> Void)?
    /// True while ScreenCaptureKit says the window shows nothing (minimized, hidden, or on another Space).
    var onBlankStatus: ((Bool) -> Void)?
    /// True when the picture is all black (typically DRM-protected video).
    var onLooksBlack: ((Bool) -> Void)?
    var onStopped: (() -> Void)?

    private let window: SCWindow
    private var stream: SCStream?
    private var sink: FrameSink?
    private(set) var settings: CaptureSettings
    private var updating = false
    private var started = false
    private var wanted: CaptureSettings?

    init(window: SCWindow, settings: CaptureSettings) {
        self.window = window
        self.settings = settings
    }

    func start() async throws {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let sink = FrameSink { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        let stream = SCStream(filter: filter, configuration: settings.configuration, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
        self.sink = sink
        self.stream = stream
        do {
            try await stream.startCapture()
        } catch {
            if self.stream === stream { self.stream = nil; self.sink = nil }
            throw error
        }
        // Closed while starting: stop() already let go of the stream, so stop it here, or it would run on unseen.
        guard self.stream === stream else {
            sink.stopped = true
            try? await stream.stopCapture()
            throw CancellationError()
        }
        started = true
        if let w = wanted { wanted = nil; update(w) }
    }

    /// Applies new settings; changes that arrive while one is applied are coalesced.
    func update(_ new: CaptureSettings) {
        guard new != settings || wanted != nil else { return }
        wanted = new
        // Changes wait until the stream has started; start() applies the latest one.
        guard started, !updating, let stream else { return }
        updating = true
        Task {
            while let next = self.wanted, self.stream === stream {
                self.wanted = nil
                do {
                    try await stream.updateConfiguration(next.configuration)
                    self.settings = next   // only once it took, so a failed change is tried again next time
                } catch {
                    break
                }
            }
            self.updating = false
        }
    }

    func stop() {
        let s = stream
        stream = nil
        sink?.stopped = true
        sink = nil
        Task { try? await s?.stopCapture() }
    }

    private func handle(_ event: FrameSink.Event) {
        guard stream != nil else { return }
        switch event {
        case .frame(let buffer): onFrame?(buffer.value)
        case .blank(let b): onBlankStatus?(b)
        case .black(let b): onLooksBlack?(b)
        case .stopped: stream = nil; onStopped?()
        }
    }
}

/// Wraps a pixel buffer to hand it from the capture queue to the main thread (it is never touched there again).
struct SendableBuffer: @unchecked Sendable { let value: CVPixelBuffer }

/// Receives ScreenCaptureKit's frames on its own queue and passes what matters to the main thread.
final class FrameSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    enum Event: Sendable { case frame(SendableBuffer), blank(Bool), black(Bool), stopped }

    let queue = DispatchQueue(label: "io.github.runtuck.overpin.capture", qos: .userInteractive)
    private let deliver: @Sendable (Event) -> Void
    // Only touched on `queue`.
    private var lastBlank: Bool?
    private var lastBlack: Bool?
    private var frameCount = 0
    private let stopFlag = OSAllocatedUnfairLock(initialState: false)
    /// Set from the main thread when the pin lets go of the stream; read on `queue`.
    var stopped: Bool {
        get { stopFlag.withLock { $0 } }
        set { stopFlag.withLock { $0 = newValue } }
    }

    init(deliver: @escaping @Sendable (Event) -> Void) {
        self.deliver = deliver
    }

    private func send(_ e: Event) {
        guard !stopped else { return }
        DispatchQueue.main.async { [deliver] in deliver(e) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, !stopped,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else { return }
        switch status {
        case .complete:
            setBlank(false)
            guard let buffer = sampleBuffer.imageBuffer else { return }
            frameCount += 1
            // About once a second, a few pixels decide whether the picture is all black (DRM video shows black).
            if frameCount % 30 == 1 {
                let black = SourceWatch.looksBlank(Self.samples(buffer))
                if black != lastBlack { lastBlack = black; send(.black(black)) }
            }
            send(.frame(SendableBuffer(value: buffer)))
        case .blank, .suspended:
            setBlank(true)
        case .stopped:
            send(.stopped)
        default:
            break // .idle: nothing changed, keep the last frame
        }
    }

    private func setBlank(_ b: Bool) {
        if b != lastBlank { lastBlank = b; send(.blank(b)) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        send(.stopped)
    }

    /// Brightness (0...1) of a 4x4 grid of pixels in a BGRA buffer.
    static func samples(_ buffer: CVPixelBuffer) -> [Double] {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        guard w > 0, h > 0 else { return [] }
        var out: [Double] = []
        for gy in 0 ..< 4 {
            for gx in 0 ..< 4 {
                let x = (w * (2 * gx + 1)) / 8, y = (h * (2 * gy + 1)) / 8
                let p = base.advanced(by: y * row + x * 4).assumingMemoryBound(to: UInt8.self)
                out.append((0.0722 * Double(p[0]) + 0.7152 * Double(p[1]) + 0.2126 * Double(p[2])) / 255)
            }
        }
        return out
    }
}
