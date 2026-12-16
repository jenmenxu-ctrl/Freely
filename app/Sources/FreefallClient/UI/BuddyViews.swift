import FreefallCore
import SwiftUI

/// Extracts and caches a 1:1 native-sized macOS arrow cursor tinted for each Freely state.
/// Keeps exact dimensions, white border, shadow and hotspot tip as NSCursor.arrow.
public enum NativeCursorRenderer {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var cache: [BuddyState: NSImage] = [:]

    public static let cursorScale: CGFloat = {
        let s = UserDefaults(suiteName: "com.apple.universalaccess")?.double(forKey: "mouseDriverCursorSize") ?? 1.0
        return s > 1.0 ? CGFloat(s) : 1.0
    }()

    public static let size: CGSize = {
        let base = NSCursor.arrow.image.size
        let w = base.width > 0 ? base.width : 28
        let h = base.height > 0 ? base.height : 40
        return CGSize(width: w * cursorScale, height: h * cursorScale)
    }()

    public static let hotSpot: CGPoint = {
        let hs = NSCursor.arrow.hotSpot
        let base = NSCursor.arrow.image.size
        if base.width > 0 && base.height > 0 {
            return CGPoint(x: hs.x * cursorScale, y: hs.y * cursorScale)
        }
        return CGPoint(x: 5 * cursorScale, y: 5 * cursorScale)
    }()

    public static func image(for state: BuddyState) -> NSImage {
        lock.lock()
        if let hit = cache[state] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let rendered = renderTinted(for: state)
        lock.lock()
        cache[state] = rendered
        lock.unlock()
        return rendered
    }

    private static func gradientColors(for state: BuddyState) -> (top: (Double, Double, Double), bottom: (Double, Double, Double))? {
        switch state {
        case .idle:
            return nil
        case .waiting, .paused:
            return ((1.00, 0.70, 0.25), (0.93, 0.46, 0.00))
        case .error:
            return ((1.00, 0.27, 0.23), (0.84, 0.00, 0.08))
        case .done:
            return ((0.20, 0.78, 0.35), (0.14, 0.54, 0.24))
        case .working, .thinking, .listening:
            return ((0.18, 0.62, 1.00), (0.00, 0.42, 0.94))
        }
    }

    private static func renderTinted(for state: BuddyState) -> NSImage {
        let src = NSCursor.arrow.image
        guard let colors = gradientColors(for: state) else { return src }
        var proposed = NSRect(origin: .zero, size: src.size)
        guard let cg = src.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            return src
        }
        let w = cg.width
        let h = cg.height
        guard w > 0, h > 0 else { return src }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return src }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let glyphMinY = Double(h) * 0.12
        let glyphMaxY = Double(h) * 0.56

        for y in 0..<h {
            let t = max(0.0, min(1.0, (Double(y) - glyphMinY) / max(1.0, glyphMaxY - glyphMinY)))
            let cr = colors.top.0 + (colors.bottom.0 - colors.top.0) * t
            let cgVal = colors.top.1 + (colors.bottom.1 - colors.top.1) * t
            let cb = colors.top.2 + (colors.bottom.2 - colors.top.2) * t

            for x in 0..<w {
                let idx = (y * w + x) * 4
                let a = Double(pixels[idx + 3]) / 255.0
                // Preserve transparent background and subtle outer drop shadow untouched.
                if a < 0.72 { continue }

                let r = Double(pixels[idx]) / (255.0 * a)
                let g = Double(pixels[idx + 1]) / (255.0 * a)
                let b = Double(pixels[idx + 2]) / (255.0 * a)
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

                // Keep bright crisp white border untouched; tint dark interior smoothly.
                if lum >= 0.48 { continue }
                let mixAmt: Double
                if lum <= 0.18 {
                    mixAmt = 1.0
                } else {
                    mixAmt = max(0.0, min(1.0, (0.48 - lum) / 0.30))
                }
                let outR = r * (1.0 - mixAmt) + cr * mixAmt
                let outG = g * (1.0 - mixAmt) + cgVal * mixAmt
                let outB = b * (1.0 - mixAmt) + cb * mixAmt

                pixels[idx] = UInt8(max(0, min(255, Int((outR * a * 255.0).rounded()))))
                pixels[idx + 1] = UInt8(max(0, min(255, Int((outG * a * 255.0).rounded()))))
                pixels[idx + 2] = UInt8(max(0, min(255, Int((outB * a * 255.0).rounded()))))
            }
        }

        guard let tintedCG = ctx.makeImage() else { return src }
        let out = NSImage(cgImage: tintedCG, size: size)
        return out
    }
}

/// Legacy vector shape kept for menu-bar / small non-cursor previews.
public struct DropShape: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        let k = rect.width / 28
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        path.move(to: p(3, 3))
        path.addLine(to: p(3, 21.6))
        path.addLine(to: p(7.9, 17.3))
        path.addLine(to: p(11.4, 24.5))
        path.addLine(to: p(14.1, 23.2))
        path.addLine(to: p(10.6, 16.0))
        path.addLine(to: p(17.0, 15.8))
        path.closeSubpath()
        return path
    }
}

/// Inner glyph helper (kept for compatibility).
struct BuddyGlyph: View {
    let state: BuddyState
    var body: some View { EmptyView() }
}

/// 1:1 native-sized tinted cursor with continuous dynamic expanding range ripples while working.
/// Canvas is 88 x 88 with exact hotspot aligned at center (44, 44).
public struct BuddyView: View {
    public static let canvasSize: CGFloat = 88

    public let state: BuddyState
    public var micLevel: Double = 0
    public var time: Double = 0
    public var breath: Double = 0
    public var burst: Double? = nil

    public init(state: BuddyState, micLevel: Double = 0, time: Double = 0, breath: Double = 0, burst: Double? = nil) {
        self.state = state
        self.micLevel = micLevel
        self.time = time
        self.breath = breath
        self.burst = burst
    }

    var glowColor: Color {
        switch state {
        case .waiting, .paused: return Theme.Palette.hold
        case .error: return Theme.Palette.cutaway
        case .done: return Theme.Palette.landed
        default: return Theme.Palette.canopy
        }
    }

    public var body: some View {
        let reduce = Theme.Motion.reduce
        let half = Self.canvasSize / 2
        let cursorSize = NativeCursorRenderer.size
        let hotSpot = NativeCursorRenderer.hotSpot
        // Place image so its hotSpot sits exactly at (half, half)
        let imgCenterX = half - hotSpot.x + cursorSize.width / 2
        let imgCenterY = half - hotSpot.y + cursorSize.height / 2
        // Optical body center of the arrow for balanced ripple origin
        let ringCenter = CGPoint(x: half + 4.5, y: half + 7.5)
        let isActiveBlue = state == .working || state == .thinking || state == .listening

        ZStack {
            if isActiveBlue && !reduce {
                let period = state == .listening ? 1.35 : 1.55
                let p0 = (time / period).truncatingRemainder(dividingBy: 1.0)
                let p1 = (p0 + 0.5).truncatingRemainder(dividingBy: 1.0)

                if state == .listening {
                    // Input / giving command mode: ripples pull INWARD from outer perimeter to cursor center
                    let maxD: CGFloat = 66.0 + micLevel * 10.0
                    let minD: CGFloat = 16.0
                    let e0 = pow(p0, 1.45)
                    let e1 = pow(p1, 1.45)
                    let d0 = maxD - (maxD - minD) * e0
                    let d1 = maxD - (maxD - minD) * e1
                    let env0 = sin(.pi * p0)
                    let env1 = sin(.pi * p1)

                    Circle()
                        .fill(glowColor.opacity(0.10 * env0))
                        .frame(width: d0, height: d0)
                        .position(ringCenter)

                    Circle()
                        .stroke(glowColor.opacity(0.78 * env0), lineWidth: 1.8)
                        .frame(width: d0, height: d0)
                        .position(ringCenter)

                    Circle()
                        .stroke(glowColor.opacity(0.55 * env1), lineWidth: 1.25)
                        .frame(width: d1, height: d1)
                        .position(ringCenter)

                    Circle()
                        .fill(glowColor.opacity(0.16 + 0.08 * sin(time * 4.5)))
                        .frame(width: 22, height: 22)
                        .blur(radius: 4)
                        .position(ringCenter)
                } else {
                    // Output / working / thinking mode: ripples expand OUTWARD from center to outer rim
                    let e0 = 1.0 - pow(1.0 - p0, 2.2)
                    let e1 = 1.0 - pow(1.0 - p1, 2.2)
                    let d0 = 18.0 + 46.0 * e0
                    let d1 = 18.0 + 46.0 * e1

                    Circle()
                        .fill(glowColor.opacity(0.11 * (1.0 - p0)))
                        .frame(width: d0, height: d0)
                        .position(ringCenter)

                    Circle()
                        .stroke(glowColor.opacity(0.76 * (1.0 - p0)), lineWidth: 1.8)
                        .frame(width: d0, height: d0)
                        .position(ringCenter)

                    Circle()
                        .stroke(glowColor.opacity(0.52 * (1.0 - p1)), lineWidth: 1.25)
                        .frame(width: d1, height: d1)
                        .position(ringCenter)

                    Circle()
                        .fill(glowColor.opacity(0.14 + 0.08 * sin(time * 4.5)))
                        .frame(width: 24, height: 24)
                        .blur(radius: 4)
                        .position(ringCenter)
                }
            } else if state == .waiting || state == .paused {
                Circle()
                    .stroke(Theme.Palette.hold.opacity(0.55), lineWidth: 1.6)
                    .frame(width: 30, height: 30)
                    .position(ringCenter)
            }

            if let b = burst, b < 0.65 {
                Circle()
                    .stroke(Theme.Palette.landed, lineWidth: 2.0)
                    .frame(width: 22 + 34 * (b / 0.65), height: 22 + 34 * (b / 0.65))
                    .opacity(0.65 * (1.0 - b / 0.65))
                    .position(ringCenter)
            }

            Image(nsImage: NativeCursorRenderer.image(for: state))
                .resizable()
                .interpolation(.high)
                .frame(width: cursorSize.width, height: cursorSize.height)
                .position(x: imgCenterX, y: imgCenterY)
                .shadow(color: isActiveBlue ? glowColor.opacity(0.45) : .clear, radius: 5, y: 1)
        }
        .frame(width: Self.canvasSize, height: Self.canvasSize)
        .accessibilityHidden(true)
    }
}

extension BuddyState {
    var usesCanopy: Bool { !(self == .waiting || self == .paused || self == .error) }
}

/// A light band sweeping across at 115 degrees every 1.1 s.
struct ShimmerBand: View {
    let time: Double
    var body: some View {
        let phase: Double = time.truncatingRemainder(dividingBy: 1.1) / 1.1
        let colors: [Color] = [Color.clear, Color.white.opacity(0.8), Theme.Palette.sky.opacity(0.5), Color.clear]
        let x: CGFloat = -24 + 48 * CGFloat(phase)
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
            .frame(width: 14, height: 48)
            .rotationEffect(.degrees(25))
            .offset(x: x)
            .frame(width: 28, height: 28)
    }
}

/// Capsule under the buddy: state dot, word, stop button.
public struct LabelPill: View {
    public let state: BuddyState
    public let text: String
    public var time: Double = 0
    public var onStop: () -> Void

    public init(state: BuddyState, text: String, time: Double = 0, onStop: @escaping () -> Void) {
        self.state = state
        self.text = text
        self.time = time
        self.onStop = onStop
    }

    public var body: some View {
        HStack(spacing: 7) {
            Circle().fill(state.dot).frame(width: 6, height: 6)
                .opacity(state == .listening ? 0.55 + 0.45 * cos(2 * .pi * time / 1.2) : 1)
            labelText
            Button(action: onStop) {
                ZStack {
                    Circle().fill(Theme.Palette.ink.opacity(0.10))
                    RoundedRectangle(cornerRadius: 1.5).fill(Theme.Palette.ink).frame(width: 7, height: 7)
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop task")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 26)
        .floatingSurface(Capsule(), material: .ultraThinMaterial)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Freely, \(text)")
    }

    @ViewBuilder var labelText: some View {
        let t = Text(text).font(Theme.Typography.label).foregroundStyle(Theme.Palette.ink)
        if state == .thinking && !Theme.Motion.reduce {
            let phase = time.truncatingRemainder(dividingBy: 1.1) / 1.1
            t.overlay(
                LinearGradient(stops: [.init(color: .clear, location: max(0, phase - 0.25)),
                                       .init(color: Theme.Palette.sky, location: phase),
                                       .init(color: .clear, location: min(1, phase + 0.25))],
                               startPoint: .leading, endPoint: .trailing)
                    .mask(t)
            )
        } else {
            t.contentTransition(.interpolate)
        }
    }
}

/// Countdown ring + summary + Cancel / Now. Replaces the label pill.
public struct ConfirmPill: View {
    public let summary: String
    public let remaining: Double
    public let total: Double
    public var hovering = false
    public var onApprove: () -> Void
    public var onCancel: () -> Void

    public init(summary: String, remaining: Double, total: Double, hovering: Bool = false,
                onApprove: @escaping () -> Void, onCancel: @escaping () -> Void)
    {
        self.summary = summary
        self.remaining = remaining
        self.total = total
        self.hovering = hovering
        self.onApprove = onApprove
        self.onCancel = onCancel
    }

    public var body: some View {
        let secs = Int(remaining.rounded(.up))
        HStack(spacing: 8) {
            ZStack {
                Circle().stroke(hovering ? Theme.Palette.hold.opacity(0.2) : Theme.Palette.ink.opacity(0.12), lineWidth: 2.2)
                Circle().trim(from: 0, to: total > 0 ? remaining / total : 0)
                    .stroke(Theme.Palette.hold, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(secs)").font(Theme.Typography.monoStrong).foregroundStyle(Theme.Palette.ink)
            }
            .frame(width: 22, height: 22)
            Text(summary).font(Theme.Typography.label).foregroundStyle(Theme.Palette.ink).lineLimit(1)
            Text(String(format: L10n.string("in %d s"), Int(secs))).font(Theme.Typography.callout.monospacedDigit()).foregroundStyle(Theme.Palette.ink2)
            Rectangle().fill(Theme.Palette.hairlineStrong).frame(width: 0.5, height: 18)
            Button("Cancel", action: onCancel)
                .buttonStyle(PillTextButton(color: Theme.Palette.ink, filled: true))
                .keyboardShortcut(.cancelAction)
            Button("Now", action: onApprove)
                .buttonStyle(PillTextButton(color: Theme.Palette.canopy, filled: false))
                .keyboardShortcut(.defaultAction)
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .frame(height: 34)
        .floatingSurface(Capsule(), material: .ultraThinMaterial)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(format: L10n.string("Freefall wants to %@ in %d seconds"), summary.lowercased(), secs))
        .accessibilityAction(named: "Cancel", onCancel)
        .accessibilityAction(named: "Do it now", onApprove)
    }
}

struct PillTextButton: ButtonStyle {
    let color: Color
    let filled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.label)
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(filled ? Theme.Palette.ink.opacity(configuration.isPressed ? 0.14 : 0.07) : .clear))
            .contentShape(Capsule())
    }
}

/// Rounded bubble with a tail toward the buddy.
public struct BubbleShape: Shape {
    public var tailOnLeft: Bool
    public func path(in r: CGRect) -> Path {
        let tail: CGFloat = 8
        let rect = CGRect(x: tailOnLeft ? r.minX + tail : r.minX, y: r.minY, width: r.width - tail, height: r.height)
        var p = Path(roundedRect: rect, cornerRadius: min(Theme.Radius.bubble, rect.height / 2), style: .continuous)
        let cy = r.midY
        if tailOnLeft {
            p.move(to: CGPoint(x: rect.minX + 1, y: cy - 5))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: cy), control: CGPoint(x: rect.minX - 2, y: cy - 1))
            p.addQuadCurve(to: CGPoint(x: rect.minX + 1, y: cy + 5), control: CGPoint(x: rect.minX - 2, y: cy + 1))
        } else {
            p.move(to: CGPoint(x: rect.maxX - 1, y: cy - 5))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: cy), control: CGPoint(x: rect.maxX + 2, y: cy - 1))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - 1, y: cy + 5), control: CGPoint(x: rect.maxX + 2, y: cy + 1))
        }
        return p
    }
}

public struct SpeechBubble: View {
    public let bubble: BuddyModel.Bubble
    public let time: Double
    public let tailOnLeft: Bool

    public var body: some View {
        let shown = String(bubble.text.prefix(bubble.visible(at: time)))
        HStack(spacing: 1) {
            Text(shown)
                .font(Theme.Typography.bubble)
                .foregroundStyle(bubble.style == .transcript ? Theme.Palette.ink2 : Theme.Palette.ink)
            if bubble.style == .transcript {
                Rectangle().fill(Theme.Palette.canopy).frame(width: 1.5, height: 15)
                    .opacity(time.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0)
            }
        }
        .lineLimit(4)
        .frame(maxWidth: 240 - 24, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 9)
        .padding(.leading, 12 + (tailOnLeft ? 8 : 0))
        .padding(.trailing, 12 + (tailOnLeft ? 0 : 8))
        .floatingSurface(BubbleShape(tailOnLeft: tailOnLeft), material: .regularMaterial)
        .opacity(bubble.opacity(at: time))
        .offset(y: -4 * (1 - bubble.opacity(at: time)))
        .accessibilityHidden(true)
    }
}
