import FreelyClient
import FreelyCore
import SwiftUI

/// Minimalist porcelain squircle icon for Freely settings.
struct PorcelainSettingsIcon: View {
    let pane: SettingsView.Pane
    var size: CGFloat = 22

    private static let charcoal = Color(red: 0.114, green: 0.114, blue: 0.122) // #1D1D1F
    private static let titanium = Color(red: 0.525, green: 0.525, blue: 0.545) // #86868B
    private static let sapphire = Color(red: 0.000, green: 0.443, blue: 0.890) // #0071E3
    private static let borderSlate = Color(red: 0.835, green: 0.835, blue: 0.863).opacity(0.92)

    var body: some View {
        let radius = size * 0.225
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white, location: 0.0),
                            .init(color: Color(red: 0.984, green: 0.984, blue: 0.992), location: 0.55),
                            .init(color: Color(red: 0.949, green: 0.949, blue: 0.965), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            shape
                .strokeBorder(Self.borderSlate, lineWidth: max(0.75, size * 0.026))
            RoundedRectangle(cornerRadius: max(1, radius - 0.5), style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.95), .white.opacity(0.25), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: max(0.6, size * 0.022)
                )
                .padding(0.5)
            Canvas { ctx, canvasSize in
                let s = min(canvasSize.width, canvasSize.height) / 100.0
                ctx.scaleBy(x: s, y: s)
                drawGlyph(in: &ctx)
            }
            .clipShape(shape)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.14), radius: max(0.8, size * 0.032), y: max(0.4, size * 0.02))
    }

    private func strokeStyle(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func fillDot(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, r: CGFloat, color: Color = sapphire) {
        let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect), with: .color(color))
    }

    private func drawGlyph(in ctx: inout GraphicsContext) {
        switch pane {
        case .general:
            for i in 0..<6 {
                let a = CGFloat(i) * (.pi / 3.0)
                var tooth = Path()
                tooth.move(to: CGPoint(x: 50 + cos(a) * 24, y: 50 + sin(a) * 24))
                tooth.addLine(to: CGPoint(x: 50 + cos(a) * 34, y: 50 + sin(a) * 34))
                ctx.stroke(tooth, with: .color(Self.charcoal), style: strokeStyle(8.5))
            }
            let outer = Path(ellipseIn: CGRect(x: 26, y: 26, width: 48, height: 48))
            ctx.fill(outer, with: .color(.white))
            ctx.stroke(outer, with: .color(Self.charcoal), style: strokeStyle(7.2))
            let inner = Path(ellipseIn: CGRect(x: 35.5, y: 35.5, width: 29, height: 29))
            ctx.stroke(inner, with: .color(Self.titanium), style: strokeStyle(4.2))
            fillDot(&ctx, x: 50, y: 50, r: 5.5)

        case .pointer:
            var arrow = Path()
            arrow.move(to: CGPoint(x: 35, y: 29))
            arrow.addLine(to: CGPoint(x: 35, y: 69))
            arrow.addLine(to: CGPoint(x: 45.5, y: 58.5))
            arrow.addLine(to: CGPoint(x: 53.5, y: 72))
            arrow.addLine(to: CGPoint(x: 62.5, y: 67))
            arrow.addLine(to: CGPoint(x: 54.5, y: 53.5))
            arrow.addLine(to: CGPoint(x: 68.5, y: 51))
            arrow.closeSubpath()
            ctx.fill(arrow, with: .color(.white))
            ctx.stroke(arrow, with: .color(Self.charcoal), style: strokeStyle(6.8))

            for r in [CGFloat(22), CGFloat(33)] {
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: 48, y: 49),
                    radius: r,
                    startAngle: .degrees(-72),
                    endAngle: .degrees(-12),
                    clockwise: false
                )
                ctx.stroke(arc, with: .color(Self.titanium), style: strokeStyle(4.6))
            }
            fillDot(&ctx, x: 26, y: 25, r: 5.5)

        case .models:
            for offset in [CGFloat(39), CGFloat(61)] {
                var pins = Path()
                pins.move(to: CGPoint(x: offset, y: 17))
                pins.addLine(to: CGPoint(x: offset, y: 26))
                pins.move(to: CGPoint(x: offset, y: 74))
                pins.addLine(to: CGPoint(x: offset, y: 83))
                pins.move(to: CGPoint(x: 17, y: offset))
                pins.addLine(to: CGPoint(x: 26, y: offset))
                pins.move(to: CGPoint(x: 74, y: offset))
                pins.addLine(to: CGPoint(x: 83, y: offset))
                ctx.stroke(pins, with: .color(Self.titanium), style: strokeStyle(5.0))
            }
            let chip = Path(roundedRect: CGRect(x: 27, y: 27, width: 46, height: 46), cornerRadius: 10)
            ctx.fill(chip, with: .color(.white))
            ctx.stroke(chip, with: .color(Self.charcoal), style: strokeStyle(6.8))
            let core = Path(roundedRect: CGRect(x: 38, y: 38, width: 24, height: 24), cornerRadius: 5)
            ctx.stroke(core, with: .color(Self.titanium), style: strokeStyle(4.2))
            fillDot(&ctx, x: 50, y: 50, r: 5.2)

        case .voice:
            let bars: [(x: CGFloat, halfH: CGFloat, color: Color)] = [
                (24, 9, Self.titanium),
                (37, 17, Self.charcoal),
                (50, 24, Self.charcoal),
                (63, 17, Self.charcoal),
                (76, 9, Self.titanium),
            ]
            for b in bars {
                var p = Path()
                p.move(to: CGPoint(x: b.x, y: 52 - b.halfH))
                p.addLine(to: CGPoint(x: b.x, y: 52 + b.halfH))
                ctx.stroke(p, with: .color(b.color), style: strokeStyle(6.6))
            }
            fillDot(&ctx, x: 76, y: 25, r: 5.5)

        case .shortcuts:
            let c1: CGFloat = 41
            let c2: CGFloat = 61
            let r: CGFloat = 8.0
            let cmd = Path { p in
                // Left-top loop
                p.addRoundedRect(in: CGRect(x: c1 - r * 2, y: c1 - r * 2 + 2, width: r * 2, height: r * 2), cornerSize: CGSize(width: r, height: r))
                // Right-top loop
                p.addRoundedRect(in: CGRect(x: c2, y: c1 - r * 2 + 2, width: r * 2, height: r * 2), cornerSize: CGSize(width: r, height: r))
                // Left-bottom loop
                p.addRoundedRect(in: CGRect(x: c1 - r * 2, y: c2 + 2, width: r * 2, height: r * 2), cornerSize: CGSize(width: r, height: r))
                // Right-bottom loop
                p.addRoundedRect(in: CGRect(x: c2, y: c2 + 2, width: r * 2, height: r * 2), cornerSize: CGSize(width: r, height: r))
                // Center box connecting the 4 loops
                p.move(to: CGPoint(x: c1, y: c1 - r * 2 + 2 + r))
                p.addLine(to: CGPoint(x: c1, y: c2 + 2 + r))
                p.move(to: CGPoint(x: c2, y: c1 - r * 2 + 2 + r))
                p.addLine(to: CGPoint(x: c2, y: c2 + 2 + r))
                p.move(to: CGPoint(x: c1 - r, y: c1 + 2))
                p.addLine(to: CGPoint(x: c2 + r, y: c1 + 2))
                p.move(to: CGPoint(x: c1 - r, y: c2 + 2))
                p.addLine(to: CGPoint(x: c2 + r, y: c2 + 2))
            }
            ctx.stroke(cmd, with: .color(Self.charcoal), style: strokeStyle(6.2))
            fillDot(&ctx, x: 78, y: 23, r: 5.2)

        case .safety:
            var shield = Path()
            shield.move(to: CGPoint(x: 50, y: 22))
            shield.addQuadCurve(to: CGPoint(x: 74, y: 31), control: CGPoint(x: 63, y: 26))
            shield.addCurve(
                to: CGPoint(x: 50, y: 80),
                control1: CGPoint(x: 74, y: 55),
                control2: CGPoint(x: 64, y: 71)
            )
            shield.addCurve(
                to: CGPoint(x: 26, y: 31),
                control1: CGPoint(x: 36, y: 71),
                control2: CGPoint(x: 26, y: 55)
            )
            shield.addQuadCurve(to: CGPoint(x: 50, y: 22), control: CGPoint(x: 37, y: 26))
            shield.closeSubpath()
            ctx.fill(shield, with: .color(.white))
            ctx.stroke(shield, with: .color(Self.charcoal), style: strokeStyle(6.8))

            var check = Path()
            check.move(to: CGPoint(x: 39, y: 51))
            check.addLine(to: CGPoint(x: 47, y: 59))
            check.addLine(to: CGPoint(x: 62, y: 42))
            ctx.stroke(check, with: .color(Self.titanium), style: strokeStyle(5.6))
            fillDot(&ctx, x: 76, y: 24, r: 5.5)

        case .privacy:
            var shackle = Path()
            shackle.move(to: CGPoint(x: 36, y: 46))
            shackle.addLine(to: CGPoint(x: 36, y: 35))
            shackle.addArc(
                center: CGPoint(x: 50, y: 35),
                radius: 14,
                startAngle: .degrees(180),
                endAngle: .degrees(0),
                clockwise: false
            )
            shackle.addLine(to: CGPoint(x: 64, y: 46))
            ctx.stroke(shackle, with: .color(Self.charcoal), style: strokeStyle(6.8))

            let bodyRect = CGRect(x: 27, y: 45, width: 46, height: 34)
            let lockBody = Path(roundedRect: bodyRect, cornerRadius: 9)
            ctx.fill(lockBody, with: .color(.white))
            ctx.stroke(lockBody, with: .color(Self.charcoal), style: strokeStyle(6.8))

            var keyholeStem = Path()
            keyholeStem.move(to: CGPoint(x: 50, y: 63))
            keyholeStem.addLine(to: CGPoint(x: 50, y: 69))
            ctx.stroke(keyholeStem, with: .color(Self.titanium), style: strokeStyle(5.0))
            fillDot(&ctx, x: 50, y: 57, r: 5.0)

        case .about:
            let ring = Path(ellipseIn: CGRect(x: 23, y: 23, width: 54, height: 54))
            ctx.fill(ring, with: .color(.white))
            ctx.stroke(ring, with: .color(Self.charcoal), style: strokeStyle(6.8))

            var stem = Path()
            stem.move(to: CGPoint(x: 50, y: 48))
            stem.addLine(to: CGPoint(x: 50, y: 65))
            ctx.stroke(stem, with: .color(Self.charcoal), style: strokeStyle(7.2))
            fillDot(&ctx, x: 50, y: 36.5, r: 5.2)
        }
    }
}

/// Settings: 760 x 560, macOS 27 System Settings style sidebar + grouped forms.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General"
        case pointer = "Pointer & Appearance"
        case models = "Models & Brain"
        case voice = "Voice"
        case shortcuts = "Shortcuts"
        case safety = "Safety"
        case privacy = "Privacy"
        case about = "About"

        var id: String { rawValue }
        var title: String { L10n.string(rawValue) }

        var summary: String {
            switch self {
            case .general:
                return L10n.string("Choose how Freely acts, runs at login, and checks for updates.")
            case .pointer:
                return L10n.string("144 Hz zero-latency Apple cursor tracking, system cursor replacement, and on-screen drawing.")
            case .models:
                return L10n.string("Switch between local models and cloud APIs with one click.")
            case .voice:
                return L10n.string("Pick your microphone, offline Chinese speech recognition, and spoken replies.")
            case .shortcuts:
                return L10n.string("Manage keyboard hotkeys and mouse middle-click controls.")
            case .safety:
                return L10n.string("Confirmations before risky actions, Esc x2 emergency stop, and pointer tolerance.")
            case .privacy:
                return L10n.string("Control what leaves this Mac, task memory, per-app notes, and macOS permissions.")
            case .about:
                return L10n.string("Model-agnostic desktop companion with native Chinese and full WeChat support.")
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    @ViewState var removeNotesApp: String?

    private static let sidebarBg = Color(red: 236.0 / 255.0, green: 239.0 / 255.0, blue: 241.0 / 255.0)
    private static let charcoalText = Color(red: 0.114, green: 0.114, blue: 0.122)

    var body: some View {
        let active = pane ?? .general
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Color.clear.frame(height: 44)
                ForEach(Pane.allCases) { p in
                    let isSelected = active == p
                    Button {
                        pane = p
                    } label: {
                        HStack(spacing: 8) {
                            PorcelainSettingsIcon(pane: p, size: 22)
                            Text(p.title)
                                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? Color.white : Self.charcoalText)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
            .frame(width: 206)
            .frame(maxHeight: .infinity)
            .background(Self.sidebarBg)

            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(width: 1)

            VStack(spacing: 0) {
                ZStack {
                    Text(active.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Self.charcoalText)
                }
                .frame(height: 40)
                .frame(maxWidth: .infinity)
                .background(Color.white)

                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(height: 0.5)

                Form {
                    paneHeaderCard(active)
                    switch active {
                    case .general: generalSections
                    case .pointer: pointerSections
                    case .models: modelsSections
                    case .voice: voiceSections
                    case .shortcuts: shortcutsSections
                    case .safety: safetySections
                    case .privacy: privacySections
                    case .about: aboutSections
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .background(Color.white)
                .toggleStyle(.switch)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
        }
        .ignoresSafeArea(.container, edges: .top)
        .tint(.accentColor)
        .environment(\.locale, Locale(identifier: state.appLanguage.rawValue))
        .id(state.appLanguage)
        .frame(width: 760, height: 560)
    }

    func paneHeaderCard(_ p: Pane) -> some View {
        Section {
            HStack(spacing: 14) {
                PorcelainSettingsIcon(pane: p, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(P.ink)
                    Text(p.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(P.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - General

    @ViewBuilder var generalSections: some View {
        Section(header: FormHeader("Language")) {
            Picker(L10n.string("Interface language"), selection: $state.appLanguage) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.nativeName).tag(lang)
                }
            }
            Text(L10n.string("Defaults to Simplified Chinese. Takes effect immediately across menus, capsule, and settings."))
                .font(T.callout).foregroundStyle(P.ink2)
        }
        Section(header: FormHeader("Behaviour")) {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Input mode") {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 270)
                }
                Text(state.mode.note).font(T.callout).foregroundStyle(P.ink2)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Speed").accessibilityHidden(true)
                    Spacer()
                    Text("Careful").font(T.caption).foregroundStyle(P.ink3)
                    Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                        .accessibilityLabel("Speed")
                    Text("Fast").font(T.caption).foregroundStyle(P.ink3)
                }
                Text("Careful waits for the screen to settle after every step.").font(T.callout).foregroundStyle(P.ink2)
            }
        }
        startupSection
        Section(header: FormHeader("Setup")) {
            LabeledContent("Onboarding") {
                Button("Run onboarding again") { state.runOnboarding() }
                    .accessibilityHint("Opens the first-run setup from the start. Your settings and consent stay.")
            }
        }
    }

    // MARK: - Pointer & Appearance

    @ViewBuilder var pointerSections: some View {
        Section(header: FormHeader("144 Hz Virtual Pointer")) {
            Toggle(isOn: $state.showBuddy) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("Show Apple virtual pointer"))
                    Text(L10n.string("Draws Freely's crisp precision cursor with live voice and thinking states."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.followCursor) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("Global cursor follow"))
                    Text(L10n.string("Tracks your mouse movement across all displays at 144 Hz."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.instantFollow) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("Zero-latency 144 Hz lock"))
                    Text(L10n.string("Locks the virtual pointer 1:1 to your cursor tip with zero lag."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            .disabled(!state.followCursor || !state.showBuddy)
            Toggle(isOn: $state.replaceSystemCursor) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("Replace system pointer"))
                    Text(L10n.string("Hides macOS's default arrow so you see the Apple virtual cursor alone. Automatically restores on stop or quit."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            .disabled(!state.followCursor || !state.showBuddy || !state.instantFollow)
        }
        Section(header: FormHeader("Drawing on screen")) {
            Toggle(isOn: $state.drawingOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let Freely draw on my screen")
                    Text("Boxes, arrows, numbered steps, notes and written answers. Esc clears them; click one to dismiss it.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.drawingsVisible) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let the model see its drawings")
                    Text("On: the drawings are in the screenshots, so the model can check where it drew. Private mode never includes them.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Picker("Pointer speed", selection: $state.cursorSpeed) {
                Text("Slow").tag(Theme.Buddy.Speed.slow)
                Text("Normal").tag(Theme.Buddy.Speed.normal)
                Text("Fast").tag(Theme.Buddy.Speed.fast)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Safety

    @ViewBuilder var safetySections: some View {
        Section(header: FormHeader("Safety")) {
            Toggle(isOn: $state.confirmRisky) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask before sending, deleting, paying or entering a password")
                    Text("Everything else runs without asking. Off: Freely never asks.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Stepper(value: $state.countdown, in: 1...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Countdown")
                        Spacer()
                        Text(String(format: L10n.string("%d s"), state.countdown))
                            .font(T.mono.monospacedDigit()).foregroundStyle(P.ink2)
                    }
                    Text("How long a confirmation waits. If you don't choose Now, Freely does not do it.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Drive mode")
                    Text("Drive uses your real mouse and keyboard. Press Esc twice to stop.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent("Stop") { Text("Esc twice, always on").foregroundStyle(P.ink2) }
            VStack(alignment: .leading, spacing: 4) {
                Picker("Pointer tolerance", selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(state.pointerTolerance.note + " " + L10n.string("Used in Drive and Dry-run.")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    // MARK: - Models & Brain

    var statusDot: some View {
        let (text, color): (String, Color) = {
            if state.isLocalMode {
                if state.localModelsLoading {
                    return (L10n.string("Detecting..."), P.hold)
                }
                if state.localModelDirty {
                    return (L10n.string("Pending"), P.hold)
                }
                if !state.localModelVerified || state.model.trimmingCharacters(in: .whitespaces).isEmpty {
                    return (L10n.string("Not connected"), P.cutaway)
                }
            }
            switch state.status {
            case .connected: return (L10n.string("Connected"), P.landed)
            case .connecting: return (L10n.string("Connecting"), P.hold)
            case .unreachable: return (L10n.string("Not reachable"), P.cutaway)
            case .off: return (L10n.string("Not connected"), P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var showAdvancedBrain = false

    private static let cloudProviders = BrainLaunch.providers.filter {
        $0.isCloud && $0.vendor != "chatgpt"
    }

    private var currentCloudKeyAccount: String? {
        BrainLaunch.provider(named: state.provider).keyAccount
    }

    @ViewBuilder var modelsSections: some View {
        Section {
            LabeledContent("Mode") {
                HStack(spacing: 12) {
                    Picker("", selection: Binding(
                        get: { state.isLocalMode },
                        set: { state.setBrainModeLocal($0) }
                    )) {
                        Text("Local Model").tag(true)
                        Text("Cloud API").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                    Spacer(minLength: 0)
                    statusDot
                    if case .unreachable = state.status {
                        Button("Retry") { state.connect() }
                    }
                }
            }
            if let note = state.brainNote {
                Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            }
        }

        if state.isLocalMode {
            Section(header: FormHeader("Local Model")) {
                LabeledContent("Local API URL") {
                    HStack(spacing: 8) {
                        TextField("", text: Binding(
                            get: { state.localEndpointURL },
                            set: { next in
                                if next != state.localEndpointURL {
                                    state.localEndpointURL = next
                                    state.localModelDirty = true
                                    state.localModelVerified = false
                                    state.localModelDisplayName = ""
                                }
                            }
                        ), prompt: Text(verbatim: "http://127.0.0.1:18888/v1"))
                            .labelsHidden()
                            .font(T.mono)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 225)
                            .onSubmit { state.confirmLocalEndpoint() }
                        Button("Confirm") { state.confirmLocalEndpoint() }
                            .disabled(state.localModelsLoading)
                    }
                }
                if state.localModelsLoading {
                    Text("Detecting local model...")
                        .font(T.callout)
                        .foregroundStyle(P.ink2)
                } else if state.localModelDirty {
                    Text("Press Return or click Confirm to connect and detect the model.")
                        .font(T.callout)
                        .foregroundStyle(.orange)
                } else if state.localModelVerified, !state.model.trimmingCharacters(in: .whitespaces).isEmpty {
                    let label = state.localModelDisplayName.isEmpty
                        ? state.model
                        : "\(state.localModelDisplayName)（\(state.model)）"
                    Text(String(format: L10n.string("Current model: %@"), label))
                        .font(T.callout)
                        .foregroundStyle(P.ink2)
                } else {
                    Text(state.localModelsError ?? L10n.string("No local model detected. Check the URL and click Confirm."))
                        .font(T.callout)
                        .foregroundStyle(.orange)
                }
            }
        } else {
            Section(header: FormHeader("Cloud API")) {
                ChatGPTPlanRow(state: state)
                if !state.useChatGPTPlan {
                    Picker("Provider", selection: Binding(
                        get: { Self.cloudProviders.contains(where: { $0.name == state.provider }) ? state.provider : (Self.cloudProviders.first?.name ?? "OpenAI") },
                        set: { name in
                            state.provider = name
                            state.model = BrainLaunch.provider(named: name).defaultModel
                            keyDraft = KeychainDraft()
                            state.brainSettingsChanged()
                        }
                    )) {
                        ForEach(Self.cloudProviders, id: \.name) { Text($0.name).tag($0.name) }
                    }
                    LabeledContent("Model name") {
                        HStack(spacing: 6) {
                            TextField("", text: $state.model)
                                .font(T.mono)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 210)
                                .onSubmit { state.brainSettingsChanged() }
                            Button("Apply") { state.brainSettingsChanged() }
                        }
                    }
                    if state.provider == "CloudBase" {
                        Picker("Preset", selection: Binding(
                            get: { state.model },
                            set: { next in
                                state.switchCloudBaseModel(next)
                            }
                        )) {
                            ForEach(BrainLaunch.cloudBaseModels, id: \.id) { item in
                                Text(item.displayName).tag(item.id)
                            }
                        }
                        LabeledContent("Gateway") {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(P.landed)
                                Text("Local Magpie (127.0.0.1:3425) · No API key needed")
                                    .font(T.callout)
                                    .foregroundStyle(P.ink2)
                            }
                        }
                    }
                    if let account = currentCloudKeyAccount {
                        if KeychainStore.has(account: account) && !keyDraft.replacing {
                            LabeledContent("API Key") {
                                HStack(spacing: 8) {
                                    Label("Saved in Keychain", systemImage: "checkmark.circle.fill")
                                        .font(T.callout)
                                        .foregroundStyle(P.landed)
                                    Button("Replace") { keyDraft.beginReplacement() }
                                }
                            }
                        } else {
                            LabeledContent("API Key") {
                                HStack(spacing: 6) {
                                    SecureField("Paste API key", text: $keyDraft.value)
                                        .frame(width: 200)
                                    Button("Save") {
                                        if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
                                            state.keySaved(account: account)
                                        }
                                    }.disabled(!keyDraft.canSave)
                                }
                            }
                        }
                        if keyDraft.saveFailed {
                            Text("Could not save to Keychain. Try again.").foregroundStyle(.red)
                        }
                    }
                    Text(state.provider == "CloudBase"
                         ? L10n.string("Connected directly to local Magpie gateway (127.0.0.1:3425) using your free CloudBase tokens.")
                         : L10n.string("Keys stay in your Mac Keychain and take effect automatically after saving."))
                        .font(T.callout)
                        .foregroundStyle(P.ink2)
                }
            }
        }

        Section {
            DisclosureGroup("Advanced Settings", isExpanded: $showAdvancedBrain) {
                if state.isLocalMode && state.localModels.count > 1 {
                    let modelChoices = state.localModels.contains(state.model)
                        ? state.localModels
                        : [state.model].filter { !$0.isEmpty } + state.localModels
                    Picker("Model", selection: Binding(
                        get: { state.model },
                        set: { next in
                            state.model = next
                            state.defaults.set(next, forKey: "lastLocalModel")
                            state.brainSettingsChanged()
                        }
                    )) {
                        ForEach(modelChoices, id: \.self) { id in
                            Text(id).font(T.mono).tag(id)
                        }
                    }
                }
                Toggle(isOn: $state.autoStartBrain) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start the brain automatically")
                        Text("Automatically launches and restarts the local brain service when settings change.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                LabeledContent("Brain service address") {
                    TextField("", text: $state.brainURL)
                        .font(T.mono)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                }
                if state.provider == "Demo" {
                    LabeledContent("Demo Mode") {
                        Button("Exit Demo Mode") { state.setBrainModeLocal(true) }
                    }
                }
            }
        }
    }

    // MARK: - Privacy

    @ViewBuilder var privacySections: some View {
        Section(header: FormHeader("What leaves your Mac")) {
            Picker("Share", selection: $state.captureMode) {
                Text("Whole screen").tag(CaptureMode.screen)
                Text("Private mode: one app").tag(CaptureMode.app)
            }
            if state.captureMode == .app {
                Picker("App to share", selection: $state.privateApp) {
                    Text("Pick an app").tag("")
                    ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                }
            }
            Text(state.sendingText + ".").font(T.callout).foregroundStyle(P.ink2)
            Text(state.captureMode == .screen
                 ? L10n.string("Every window on the display you are using streams to the model while Freely runs, plus your voice and the text of the app you are using.")
                 : L10n.string("Only that app's windows are sent; everything else is blacked out, and Freely reads and acts in that app only."))
                .font(T.callout).foregroundStyle(P.ink2)
            if state.companion.memoryEnabled {
                Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
        Section(header: FormHeader("What the model sees")) {
            Toggle("Let the model see Freely", isOn: $state.letModelSeeFreely)
            Text("Off: the buddy, pills and popover are hidden from screen capture.").font(T.callout).foregroundStyle(P.ink2)
        }
        memorySection
        appNotesSection
        Section(header: FormHeader("Permissions")) {
            permissionRow("Screen Recording", CGPreflightScreenCaptureAccess()) {
                PermissionsModel.open("Privacy_ScreenCapture")
            }
            permissionRow("Accessibility", AXIsProcessTrusted()) {
                PermissionsModel.open("Privacy_Accessibility")
            }
            permissionRow("Microphone", mic.status == .authorized,
                          button: mic.status == .notDetermined ? "Allow" : "Open") {
                Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
            }
            .disabled(mic.requesting)
            .onAppear { mic.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                mic.refresh()
            }
        }
    }

    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "Open", action: @escaping () -> Void) -> some View {
        LabeledContent(L10n.string(name)) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                Button(L10n.string(button), action: action)
            }
        }
    }

    // MARK: - Shortcuts

    @ViewBuilder var shortcutsSections: some View {
        Section(header: FormHeader("Keys")) {
            LabeledContent("Push to talk (hold)") {
                ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                 clearable: false) { s in
                    if let s { state.companion.talk = s }
                }
            }
            LabeledContent("Open the command box") {
                ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                 clearable: true) { s in
                    state.companion.open = s
                }
            }
            if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
            LabeledContent("Stop everything") { Keycap(text: "Esc Esc") }
            LabeledContent("Also stop with") {
                ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                 clearable: true) { s in
                    state.companion.stop = s
                }
            }
            LabeledContent("Confirm / cancel") { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
            if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
            Text("Esc twice always stops everything and cannot be changed. Shortcuts macOS already uses (Spotlight, screenshots, app switching and others) are refused.")
                .font(T.callout).foregroundStyle(P.ink2)
            if state.companion.talk != .defaultTalk {
                Button("Restore ⌃Space") { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
            }
        }
        Section(header: FormHeader("Middle-Click Control")) {
            LabeledContent(L10n.string("Middle-click")) {
                Text(L10n.string("Open capsule / submit text / close when empty"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            LabeledContent(L10n.string("Long press middle-click")) {
                Text(L10n.string("Emergency stop (Esc x2)"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    // MARK: - Voice

    @ViewState var microphoneList: [AudioInputDevice] = []

    @ViewBuilder var voiceSections: some View {
        Section(header: FormHeader("Voice")) {
            Picker("Microphone", selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                    set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                Text("System default").tag("")
                ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                    Text("Not connected (system default)").tag(uid)
                }
            }
            LabeledContent("Format") { Text("24 kHz mono, 40 ms chunks").font(T.mono).foregroundStyle(P.ink2) }
            Text("The microphone opens while you hold the talk keys, and stays open while Live is on. A chosen microphone that is unplugged falls back to the system default.")
                .font(T.callout).foregroundStyle(P.ink2)
                .onAppear { microphoneList = state.microphones.inputDevices() }
        }
        Section(header: FormHeader("Speech to text")) {
            Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Voice stays on this Mac")
                    Text("Your speech is turned into text by a Whisper server on this Mac (\(BrainLaunch.Voice.localURL)), never sent to a cloud service. The text of your request still goes to the model you picked. Live mode stays off while this is on, because it streams your voice to its model. Set up the server once: the README section Voice that stays on your Mac.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Picker("Language", selection: Binding(get: { state.voiceLanguage }, set: { code in
                state.voiceLanguage = code
                state.brainSettingsChanged()
            })) {
                ForEach(BrainLaunch.Voice.languages, id: \.code) { Text(L10n.string($0.name)).tag($0.code) }
            }
            Text("The language you speak. It goes to speech to text and tells the model how to read your request. Applies to the brain Freely starts.")
                .font(T.callout).foregroundStyle(P.ink2)
        }
        SpeechRecognitionSection(state: state)
        Section(header: FormHeader("Spoken replies")) {
            Toggle(isOn: $state.voiceOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Speak replies")
                    Text("Off by default. Answers are always written on screen; this reads them out loud too.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Picker("Voice engine", selection: $state.voiceEngine) {
                Text("On this Mac").tag(SpeechSettings.Engine.system)
                Text("OpenAI (cloud)").tag(SpeechSettings.Engine.openai)
            }
            .disabled(!state.voiceOn)
            .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
            Picker("Voice", selection: $state.voiceName) {
                Text("Default").tag("")
                if state.voiceEngine == .system {
                    ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                } else {
                    ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                }
            }
            .disabled(!state.voiceOn)
            HStack {
                Text("Rate").accessibilityHidden(true)
                Spacer()
                Text("Slow").font(T.caption).foregroundStyle(P.ink3)
                Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                    .accessibilityLabel("Speech rate")
                Text("Fast").font(T.caption).foregroundStyle(P.ink3)
            }
            .disabled(!state.voiceOn)
            LabeledContent("Test") {
                Button("Play a test reply") { state.playTestReply() }
                    .accessibilityHint("Speaks one sample line in the chosen voice. No microphone needed.")
            }
            .disabled(!state.voiceOn)
            Text(state.voiceEngine == .system
                 ? L10n.string("Spoken on this Mac: no key, nothing leaves your computer. The talk keys or Esc stop it at once.")
                 : (KeychainStore.has(account: "OPENAI_API_KEY")
                    ? L10n.string("Each reply's text goes to OpenAI with your OpenAI key and plays as it streams. The talk keys or Esc stop it at once.")
                    : L10n.string("Needs an OpenAI key (Settings > Models). Until then replies are spoken on this Mac.")))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    // MARK: - Startup, Memory, Notes, About

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader("Startup")) {
            Toggle("Open Freely at login", isOn: Binding(get: { launchAtLogin }, set: { on in
                let ok = state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
                if ok && launchAtLogin { state.loginReminderDismissed = true }
            }))
            Text(launchNote ?? L10n.string(
                launchAtLogin
                    ? "Enabled: Freely will open automatically when you log in."
                    : "Recommended: turn this on so Freely starts automatically when your Mac boots."
            ))
            .font(T.callout).foregroundStyle(P.ink2)
            Toggle(isOn: $state.updateDaily) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check for updates once a day")
                    Text("Asks GitHub for a newer signed release and only tells you; nothing downloads without your OK. Off: Freely checks only when you pick Check for Updates in the menu-bar icon's right-click menu.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var memoryContents = MemoryStore.Contents()

    var memorySection: some View {
        Section(header: FormHeader("Memory")) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember my recent tasks and preferences")
                    Text("Kept only on this Mac in ~/.freely/memory.json (readable by you alone). A short summary goes to the model you picked with each request, so it plans with your context. Nothing else leaves the Mac.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if memoryContents.isEmpty {
                Text("Nothing remembered yet.").font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent("Preference") { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent("Task") { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button("Clear memory") {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            .disabled(memoryContents.isEmpty)
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    var appNotesSection: some View {
        Section(header: FormHeader("Notes for one app")) {
            Text("Instructions the model follows in one app only, such as how to sign emails in your mail app. An app's notes are sent only with requests while that app is the one Freely works in or the one in front, never for other apps. They never turn confirmations off.")
                .font(T.callout).foregroundStyle(P.ink2)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text("Notes are off in the brain's config (app_notes = false), so none are sent.")
                    .font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button("Remove") { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker("App", selection: $noteApp) {
                Text("Choose a running app").tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField("Note", text: $noteText, prompt: Text("One line, up to 200 characters"))
            Button("Add note") {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            String(format: L10n.string("Remove all notes for %@?"), removeNotesApp ?? L10n.string("this app")),
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove all notes", role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button("Cancel", role: .cancel) { removeNotesApp = nil }
        } message: {
            Text("Every note for this app is deleted. This cannot be undone.")
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    @ViewBuilder var aboutSections: some View {
        Section {
            LabeledContent(L10n.string("App Name")) {
                Text("Freely")
                    .font(T.callout.weight(.semibold)).foregroundStyle(P.ink)
            }
            LabeledContent(L10n.string("Edition")) {
                Text(L10n.string("Full WeChat Support"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            LabeledContent(L10n.string("Version")) {
                Text(Freely.version).font(T.mono).foregroundStyle(P.ink2)
            }
            LabeledContent(L10n.string("Author")) {
                Text("jenmenxu")
                    .font(T.callout.weight(.medium)).foregroundStyle(P.ink)
            }
            LabeledContent(L10n.string("License")) {
                Text("MIT License")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }
}
