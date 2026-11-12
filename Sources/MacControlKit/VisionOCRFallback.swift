import Foundation
import Cocoa
import ScreenCaptureKit
import Vision

public final class VisionOCRFallback: @unchecked Sendable {
    public static let shared = VisionOCRFallback()

    private init() {}

    /// Performs local Vision OCR on a specified screen rectangle or the active window
    /// - Parameters:
    ///   - customRect: Target region in screen coordinates (optional)
    ///   - languages: OCR recognition languages (defaults to Chinese and English)
    /// - Returns: Compact OCR handle list and elapsed execution duration
    public func scanRegion(
        customRect: CGRect? = nil,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> (dsl: String, nodes: [UIElementNode], durationMs: Double) {
        let t0 = CFAbsoluteTimeGetCurrent()

        // 1. Determine target rectangle
        let targetRect: CGRect
        if let r = customRect, r.width > 0 && r.height > 0 {
            targetRect = r
        } else if let winRect = EphemeralRegistry.shared.getLastSnapshot()?.windowRect,
                  winRect.width > 0 && winRect.height > 0 {
            targetRect = winRect
        } else {
            // Fallback to frontmost app active window rect
            let (_, snapshot, _) = AXTreeDumper.shared.getUIState(refresh: true, diff: false)
            if let winRect = snapshot?.windowRect, winRect.width > 0 && winRect.height > 0 {
                targetRect = winRect
            } else {
                targetRect = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            }
        }

        // 2. Capture target region via ScreenCaptureKit with multi-display awareness
        let shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let centerPoint = CGPoint(x: targetRect.midX, y: targetRect.midY)
        guard let display = shareableContent.displays.first(where: { disp in
            let frame = CGRect(x: CGFloat(disp.frame.origin.x), y: CGFloat(disp.frame.origin.y), width: CGFloat(disp.width), height: CGFloat(disp.height))
            return frame.contains(centerPoint) || frame.intersects(targetRect)
        }) ?? shareableContent.displays.first else {
            throw NSError(domain: "VisionOCRFallback", code: 1, userInfo: [NSLocalizedDescriptionKey: "No display available for capture"])
        }

        let dispOrigin = display.frame.origin
        let localRect = CGRect(
            x: targetRect.origin.x - CGFloat(dispOrigin.x),
            y: targetRect.origin.y - CGFloat(dispOrigin.y),
            width: targetRect.width,
            height: targetRect.height
        )

        // Always exclude NotchAgent / self windows so OCR never reads the notch UI.
        let excludeWindows = shareableContent.windows.filter { win in
            let app = win.owningApplication
            return SelfAppFilter.isSelf(
                bundleId: app?.bundleIdentifier,
                appName: app?.applicationName,
                pid: app.map { pid_t($0.processID) }
            )
        }
        let filter = SCContentFilter(display: display, excludingWindows: excludeWindows)
        let config = SCStreamConfiguration()
        config.sourceRect = (dispOrigin.x == 0 && dispOrigin.y == 0) ? targetRect : localRect
        config.width = max(1, Int(targetRect.width))
        config.height = max(1, Int(targetRect.height))
        config.showsCursor = false

        let capturedImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        // 3. Local Apple Vision OCR (Hardware Accelerated on ANE)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: capturedImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        let selfRects = SelfAppFilter.selfWindowRects()
        var ocrNodes: [UIElementNode] = []
        var dslLines: [String] = [
            "[OCR Region: (\(Int(targetRect.origin.x)),\(Int(targetRect.origin.y)),\(Int(targetRect.width)),\(Int(targetRect.height))) | self UI filtered]"
        ]

        var counter = 1
        for obs in observations {
            guard let candidate = obs.topCandidates(1).first else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }

            // Convert Vision normalized coordinates (bottom-left 0,0) to screen coordinates
            let box = obs.boundingBox
            let imgX = box.origin.x * targetRect.width
            let imgY = (1.0 - box.origin.y - box.size.height) * targetRect.height
            let imgW = box.size.width * targetRect.width
            let imgH = box.size.height * targetRect.height

            let screenX = targetRect.origin.x + imgX
            let screenY = targetRect.origin.y + imgY
            let centerX = screenX + imgW / 2.0
            let centerY = screenY + imgH / 2.0
            let center = CGPoint(x: centerX, y: centerY)

            // Drop any OCR hit that lands on the NotchAgent panel even if capture exclusion missed it.
            if selfRects.contains(where: { $0.contains(center) }) {
                continue
            }

            let id = "@ocr_\(counter)"
            let node = UIElementNode(
                id: id,
                role: "text",
                title: text,
                rect: CGRect(x: screenX, y: screenY, width: imgW, height: imgH),
                isOCR: true,
                ocrCenter: center
            )

            ocrNodes.append(node)
            dslLines.append("\(id) text \"\(text)\" at (\(Int(centerX)), \(Int(centerY)))")
            counter += 1
        }

        if ocrNodes.isEmpty {
            dslLines.append("[No text detected in region]")
        }

        // Register in ephemeral map for instant click("@ocr_x")
        EphemeralRegistry.shared.registerOCR(nodes: ocrNodes)

        let elapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return (dslLines.joined(separator: "\n"), ocrNodes, elapsed)
    }
}
