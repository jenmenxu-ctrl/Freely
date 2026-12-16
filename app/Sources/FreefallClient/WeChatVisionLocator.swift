import AppKit
import CoreGraphics
import FreefallCore
import ImageIO
import Vision

/// Finds the WeChat main window on the live screenshot, wherever it sits, and locates
/// both instant pixel-geometry targets (< 3 ms, zero OCR delay) and two-strip OCR
/// contact names / selected-row flag / chat header. WeChat draws its own controls via Qt,
/// so macOS accessibility sees almost nothing inside it. Every coordinate is 0-1000 grid.
public enum WeChatVisionLocator {
    /// Measured geometry on WeChat 4 for macOS (in points relative to main window).
    static let sidebarWidthPt: Double = 59
    static let defaultSplitPt: Double = 262
    static let barFromBottomPt: Double = 33
    static let inputFromBottomPt: Double = 68
    static let emojiFromSplitPt: Double = 31
    static let favoritesAttachFromSplitPt: Double = 67
    static let fileFromSplitPt: Double = 103
    static let screenshotFromSplitPt: Double = 139
    static let voiceMsgFromSplitPt: Double = 189
    static let heartFromEmojiXPt: Double = -101
    static let heartFromEmojiYPt: Double = -44

    private static let warmUpLock = NSLock()
    private static var warmedUp = false
    private static var _isWarm = false

    static var isWarm: Bool {
        warmUpLock.lock(); defer { warmUpLock.unlock() }
        return _isWarm
    }

    static func markWarm() {
        warmUpLock.lock()
        _isWarm = true
        warmUpLock.unlock()
    }

    /// Pre-loads CoreML text recognition models in the background once per process
    /// so Turn-1 WeChat OCR runs without cold-start delay.
    public static func warmUp() {
        warmUpLock.lock()
        let shouldRun = !warmedUp
        warmedUp = true
        warmUpLock.unlock()
        guard shouldRun else { return }

        DispatchQueue.global(qos: .utility).async {
            guard let ctx = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 256,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let img = ctx.makeImage()
            else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
            markWarm()
        }
    }

    struct FastContext {
        let win: CGRect
        let px0: Double
        let py0: Double
        let px1: Double
        let py1: Double
        let winWpx: Double
        let winHpx: Double
        let kx: Double
        let ky: Double
        let crop: CGImage
        let cw: Double
        let ch: Double
        let fx: Double
        let fy: Double
        let splitPx: Double
        let shotW: Double
        let shotH: Double

        func pt(_ v: Double) -> Double { v * kx }
        func ptY(_ v: Double) -> Double { v * ky }
        func grid(_ framePxX: Double, _ framePxY: Double) -> [JSONValue] {
            let gx = min(1000, max(0, (framePxX / shotW * 1000).rounded()))
            let gy = min(1000, max(0, (framePxY / shotH * 1000).rounded()))
            return [.number(gx), .number(gy)]
        }
        func pointObj(_ framePxX: Double, _ framePxY: Double) -> JSONValue {
            let g = grid(framePxX, framePxY)
            return .object(["x": g[0], "y": g[1]])
        }
    }

    /// The WeChat main window in Quartz global points, only when nothing covers its centre.
    static func visibleWindow() -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        var layerZero: [(owner: String, name: String, rect: CGRect)] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let owner = w[kCGWindowOwnerName as String] as? String,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = (b["X"] as? NSNumber)?.doubleValue, let y = (b["Y"] as? NSNumber)?.doubleValue,
                  let ww = (b["Width"] as? NSNumber)?.doubleValue, let hh = (b["Height"] as? NSNumber)?.doubleValue
            else { continue }
            let name = (w[kCGWindowName as String] as? String) ?? ""
            layerZero.append((owner, name, CGRect(x: x, y: y, width: ww, height: hh)))
        }
        let isWeChat: ((owner: String, name: String, rect: CGRect)) -> Bool = {
            ($0.owner == "微信" || $0.owner == "WeChat") && $0.rect.width >= 500 && $0.rect.height >= 400
        }
        let mainIdx = layerZero.firstIndex {
            isWeChat($0) && ($0.name == "微信" || $0.name == "WeChat" || $0.name.isEmpty)
        } ?? layerZero.firstIndex {
            isWeChat($0) && !$0.name.contains("朋友圈") && !$0.name.contains("(窗口)")
        }
        guard let idx = mainIdx else { return nil }
        let rect = layerZero[idx].rect
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        for earlier in layerZero[..<idx] where earlier.rect.contains(centre) && earlier.rect.width > 120 {
            return nil  // another window covers WeChat: the screenshot does not show it
        }
        return rect
    }

    private static func isNoise(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.count <= 1 { return true }
        if t.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil { return true }
        if t.hasPrefix("昨天") || t.hasPrefix("星期") || t.hasPrefix("前天") { return true }
        if t.range(of: #"^\d{1,2}/\d{1,2}(/\d{1,4})?$"#, options: .regularExpression) != nil { return true }
        return false
    }

    private static func prepare(frameJPEG: Data, mapping m: Mapping) -> FastContext? {
        guard let win = visibleWindow() else { return nil }
        let kx = Double(m.shotW) / m.display.widthPt
        let ky = Double(m.shotH) / m.display.heightPt
        let px0 = max(0, (win.minX - m.display.x) * kx), py0 = max(0, (win.minY - m.display.y) * ky)
        let px1 = min(Double(m.shotW), (win.maxX - m.display.x) * kx)
        let py1 = min(Double(m.shotH), (win.maxY - m.display.y) * ky)
        guard px1 - px0 > 200, py1 - py0 > 160 else { return nil }
        guard let src = CGImageSourceCreateWithData(frameJPEG as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let sx = Double(full.width) / Double(m.shotW), sy = Double(full.height) / Double(m.shotH)
        let cropRect = CGRect(x: px0 * sx, y: py0 * sy, width: (px1 - px0) * sx, height: (py1 - py0) * sy).integral
        guard let crop = full.cropping(to: cropRect) else { return nil }
        let cw = Double(crop.width), ch = Double(crop.height)
        let fx = (px1 - px0) / cw, fy = (py1 - py0) / ch

        var splitPx = defaultSplitPt * kx
        if let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
           let data = ctx.data {
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            let buf = data.bindMemory(to: UInt8.self, capacity: crop.width * crop.height * 4)
            let lo = max(4, Int(210 * kx / fx)), hi = min(crop.width - 8, Int(320 * kx / fx))
            var rowBestXs: [Int] = []
            if lo + 8 < hi {
                for frac in [0.06, 0.12, 0.18] {
                    let row = min(crop.height - 1, max(0, Int(ch * frac)))
                    func lum(_ x: Int) -> Int {
                        let o = (row * crop.width + x) * 4
                        return (Int(buf[o]) * 3 + Int(buf[o + 1]) * 6 + Int(buf[o + 2])) / 10
                    }
                    var best = 0, bestX = -1
                    for x in (lo + 4)..<(hi - 4) {
                        let left = (lum(x - 4) + lum(x - 3) + lum(x - 2)) / 3
                        let right = (lum(x + 2) + lum(x + 3) + lum(x + 4)) / 3
                        if right - left > best { best = right - left; bestX = x }
                    }
                    if bestX > 0, best >= 4 {
                        rowBestXs.append(bestX)
                    }
                }
            }
            if rowBestXs.count >= 2 {
                rowBestXs.sort()
                splitPx = Double(rowBestXs[rowBestXs.count / 2]) * fx
            }
        }

        return FastContext(
            win: win, px0: px0, py0: py0, px1: px1, py1: py1,
            winWpx: win.width * kx, winHpx: win.height * ky,
            kx: kx, ky: ky, crop: crop, cw: cw, ch: ch, fx: fx, fy: fy,
            splitPx: splitPx, shotW: Double(m.shotW), shotH: Double(m.shotH)
        )
    }

    /// Instant (< 3 ms) universal WeChat geometry map: never blocks on Vision OCR cold-start.
    static func locateFast(frameJPEG: Data, mapping m: Mapping) -> [String: JSONValue]? {
        let kx = Double(m.shotW) / m.display.widthPt
        let ky = Double(m.shotH) / m.display.heightPt
        func gridPoint(_ globalX: Double, _ globalY: Double) -> JSONValue {
            let fx = min(Double(m.shotW), max(0, (globalX - m.display.x) * kx))
            let fy = min(Double(m.shotH), max(0, (globalY - m.display.y) * ky))
            let gx = min(1000, max(0, (fx / Double(m.shotW) * 1000).rounded()))
            let gy = min(1000, max(0, (fy / Double(m.shotH) * 1000).rounded()))
            return .object(["x": .number(gx), "y": .number(gy)])
        }
        var extraOverlay: [String: JSONValue] = [:]
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let owner = w[kCGWindowOwnerName as String] as? String,
                      owner == "微信" || owner == "WeChat",
                      let b = w[kCGWindowBounds as String] as? [String: Any],
                      let x = (b["X"] as? NSNumber)?.doubleValue, let y = (b["Y"] as? NSNumber)?.doubleValue,
                      let ww = (b["Width"] as? NSNumber)?.doubleValue, let hh = (b["Height"] as? NSNumber)?.doubleValue
                else { continue }
                let name = (w[kCGWindowName as String] as? String) ?? ""
                if (name == "朋友圈" || name.isEmpty), ww >= 320, ww <= 420, hh >= 380, hh <= 560 {
                    extraOverlay["moments_compose_open"] = .bool(true)
                    extraOverlay["moments_text_box"] = gridPoint(x + 120, y + 55)
                    extraOverlay["moments_cancel_button"] = gridPoint(x + 115, y + hh - 46)
                    extraOverlay["moments_publish_button"] = gridPoint(x + 245, y + hh - 46)
                    break
                }
                if name == "朋友圈", ww >= 400, hh >= 500, extraOverlay["moments_camera_button"] == nil {
                    extraOverlay["moments_camera_button"] = gridPoint(x + ww - 32, y + 25)
                }
            }
        }
        guard let c = prepare(frameJPEG: frameJPEG, mapping: m) else {
            return extraOverlay.isEmpty ? nil : extraOverlay
        }
        let navX = c.px0 + c.pt(sidebarWidthPt * 0.5)
        let sideW = c.pt(sidebarWidthPt)
        let listCenterX = c.px0 + sideW + max(c.pt(40), (c.splitPx - sideW) * 0.5)
        let searchX = c.px0 + sideW + max(c.pt(32), (c.splitPx - sideW - c.pt(34)) * 0.5)
        let topBarY = c.py0 + c.ptY(28)

        let rightStart = c.px0 + c.splitPx
        let rightW = max(c.pt(120), c.winWpx - c.splitPx)
        let barY = c.py0 + c.winHpx - c.ptY(barFromBottomPt)
        let emojiX = rightStart + c.pt(emojiFromSplitPt)

        var out: [String: JSONValue] = [
            "nav_chat": c.pointObj(navX, c.py0 + c.ptY(122)),
            "nav_contacts": c.pointObj(navX, c.py0 + c.ptY(166)),
            "nav_favorites": c.pointObj(navX, c.py0 + c.ptY(218)),
            "nav_moments": c.pointObj(navX, c.py0 + c.ptY(263)),
            "moments_menu_item": c.pointObj(c.px0 + c.pt(140), c.py0 + c.ptY(76)),
            "moments_camera_button": c.pointObj(c.px0 + c.winWpx - c.pt(79), c.py0 + c.ptY(27)),
            "search_box": c.pointObj(searchX, topBarY),
            "new_chat_button": c.pointObj(rightStart - c.pt(22), topBarY),
            "chat_list_area": c.pointObj(listCenterX, c.py0 + c.winHpx * 0.5),
            "messages_area": c.pointObj(rightStart + rightW * 0.5, c.py0 + c.winHpx * 0.45),
            "voice_call_button": c.pointObj(c.px0 + c.winWpx - c.pt(70), topBarY),
            "chat_more_button": c.pointObj(c.px0 + c.winWpx - c.pt(30), topBarY),
            "input_box": c.pointObj(rightStart + rightW * 0.35, c.py0 + c.winHpx - c.ptY(inputFromBottomPt)),
            "send_button": c.pointObj(c.px0 + c.winWpx - c.pt(48), barY),
            "emoji_button": c.pointObj(emojiX, barY),
            "favorites_attach_button": c.pointObj(rightStart + c.pt(favoritesAttachFromSplitPt), barY),
            "file_button": c.pointObj(rightStart + c.pt(fileFromSplitPt), barY),
            "screenshot_button": c.pointObj(rightStart + c.pt(screenshotFromSplitPt), barY),
            "voice_msg_button": c.pointObj(rightStart + c.pt(voiceMsgFromSplitPt), barY),
            "emoji_heart_tab": c.pointObj(emojiX + c.pt(heartFromEmojiXPt), barY + c.ptY(heartFromEmojiYPt)),
            "emoji_sticker_1": c.pointObj(emojiX - c.pt(177), barY - c.ptY(440)),
            "emoji_sticker_2": c.pointObj(emojiX - c.pt(89), barY - c.ptY(440)),
        ]
        for (k, v) in extraOverlay { out[k] = v }
        return out
    }

    private struct Obs { var text: String; var x: Double; var y: Double; var w: Double }

    private static func ocrStrip(_ image: CGImage, rect: CGRect, fx: Double, fy: Double) -> [Obs] {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let r = rect.integral.intersection(bounds)
        guard !r.isEmpty, r.width >= 8, r.height >= 8, let strip = image.cropping(to: r) else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["zh-Hans", "en-US"]
        req.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: strip, options: [:])
        guard (try? handler.perform([req])) != nil, let results = req.results else { return [] }
        var out: [Obs] = []
        for o in results {
            guard let top = o.topCandidates(1).first else { continue }
            let b = o.boundingBox
            let x = (Double(r.minX) + b.midX * Double(r.width)) * fx
            let y = (Double(r.minY) + (1 - b.midY) * Double(r.height)) * fy
            let w = b.width * Double(r.width) * fx
            out.append(Obs(text: top.string, x: x, y: y, w: w))
        }
        return out
    }

    /// Two-strip OCR (header + left chat list only, native frame pixels without 2x smear)
    /// plus green selected-row detection that inherits the crisp `chat_header` string.
    static func locateOCR(frameJPEG: Data, mapping m: Mapping) -> [String: JSONValue]? {
        guard let c = prepare(frameJPEG: frameJPEG, mapping: m) else { return nil }

        var rgbaBuf: [UInt8]?
        if let ctx = CGContext(data: nil, width: c.crop.width, height: c.crop.height, bitsPerComponent: 8,
                               bytesPerRow: c.crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(c.crop, in: CGRect(x: 0, y: 0, width: c.crop.width, height: c.crop.height))
            if let ptr = ctx.data {
                rgbaBuf = Array(UnsafeBufferPointer(start: ptr.bindMemory(to: UInt8.self, capacity: c.crop.width * c.crop.height * 4),
                                                    count: c.crop.width * c.crop.height * 4))
            }
        }
        func isGreenSelected(rowYFramePx: Double) -> Bool {
            guard let buf = rgbaBuf else { return false }
            let cx = min(c.crop.width - 2, max(1, Int((c.splitPx * 0.85) / c.fx)))
            let cy = min(c.crop.height - 2, max(1, Int(rowYFramePx / c.fy)))
            let o = (cy * c.crop.width + cx) * 4
            let r = Int(buf[o]), g = Int(buf[o + 1]), b = Int(buf[o + 2])
            return g > 135 && (g - r) > 40 && (g - b) > 20
        }

        let headerRect = CGRect(
            x: (c.splitPx + c.pt(6)) / c.fx,
            y: 0,
            width: max(0, (c.winWpx - c.splitPx - c.pt(76)) / c.fx),
            height: c.ptY(54) / c.fy
        )
        let headerObs = ocrStrip(c.crop, rect: headerRect, fx: c.fx, fy: c.fy)
            .filter { !isNoise($0.text) }
        let header = headerObs.min(by: { $0.x < $1.x })?.text

        let contactsRect = CGRect(
            x: c.pt(59) / c.fx,
            y: c.ptY(50) / c.fy,
            width: max(0, (c.splitPx - c.pt(67)) / c.fx),
            height: max(0, (c.winHpx - c.ptY(56)) / c.fy)
        )
        let listObs = ocrStrip(c.crop, rect: contactsRect, fx: c.fx, fy: c.fy)
            .filter { !isNoise($0.text) }
            .sorted { $0.y < $1.y }

        var rows: [[Obs]] = []
        for o in listObs {
            if var last = rows.last, let ly = last.last?.y, o.y - ly < c.ptY(34) {
                last.append(o)
                rows[rows.count - 1] = last
            } else {
                rows.append([o])
            }
        }
        var contacts: [JSONValue] = []
        for r in rows.prefix(10) {
            let minY = r.map(\.y).min() ?? 0
            guard let nameObs = r.filter({ $0.y - minY < c.ptY(10) }).min(by: { $0.x < $1.x }) else { continue }
            let rowCenterY = nameObs.y + c.ptY(11)
            let g = c.grid(c.px0 + c.splitPx * 0.55, c.py0 + rowCenterY)
            let selected = isGreenSelected(rowYFramePx: rowCenterY)
            let displayName = (selected && header != nil && !header!.isEmpty) ? header! : nameObs.text
            var entry: [String: JSONValue] = ["name": .string(displayName), "x": g[0], "y": g[1]]
            if selected {
                entry["selected"] = .bool(true)
            }
            contacts.append(.object(entry))
        }

        var out: [String: JSONValue] = ["contacts": .array(contacts)]
        if let header { out["chat_header"] = .string(header) }
        markWarm()
        return out
    }
}
