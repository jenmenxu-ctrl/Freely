import FreelyClient
import FreelyCore
import SwiftUI

/// Menu-bar capsule popover: Apple AirPods-style frosted glass floating pill.
/// Width 360. Keeps only status, Live pill, Shortcuts pill, Settings gear, and capsule input bar.
struct PopoverView: View {
    @ObservedObject var state: AppState
    var openSettings: () -> Void = {}
    var openHistory: () -> Void = {}
    @FocusState var askFocused: Bool
    @State private var showShortcutsDrawer = false
    @State private var liveTip: String? = nil
    @ViewState private var launchAtLogin = false
    @ViewState private var launchError: String? = nil

    var body: some View {
        VStack(spacing: 12) {
            topCapsuleRow
            capsuleInputBar
            if showShortcutsDrawer {
                shortcutsDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if !launchAtLogin && !state.loginReminderDismissed && state.current == nil {
                loginReminderPill
                    .transition(.opacity)
            }
            if let tip = liveTip {
                liveNoticeBar(tip)
                    .transition(.opacity)
            }
            if let t = state.current {
                activeTaskPill(t)
                    .transition(.opacity)
            } else if let a = state.answer {
                compactAnswerPill(a)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 360)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(P.surface.opacity(0.28))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.35), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: showShortcutsDrawer)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: state.live)
        .environment(\.locale, Locale(identifier: state.appLanguage.rawValue))
        .id(state.appLanguage)
        .onAppear {
            askFocused = true
            launchAtLogin = state.loginItem.isOn
            launchError = nil
            if state.current == nil && state.pendingText.isEmpty && !state.live && !state.listening {
                state.overlay.model.microphoneOpen = true
                state.overlay.model.set(state: .listening)
            }
        }
        .onDisappear {
            if !state.live && !state.listening {
                state.overlay.model.microphoneOpen = false
                if state.current == nil && state.pendingText.isEmpty && state.overlay.model.state == .listening {
                    state.overlay.model.set(state: .idle, text: "")
                }
            }
        }
        .onChange(of: state.live) { _, isOn in
            if isOn { liveTip = nil }
        }
    }

    // MARK: - Top Minimal Bar

    var statusInfo: (String, Color) {
        switch state.status {
        case .off: return (L10n.string("Not connected"), Color.secondary)
        case .connecting: return (L10n.string("Connecting"), Color.orange)
        case .unreachable: return (L10n.string("Not reachable"), Color.red)
        case .connected:
            let s = state.menuBarActivity.displayLabel
            return s == .idle ? (L10n.string("Ready"), Color.green) : (s.word, Color.accentColor)
        }
    }

    var topCapsuleRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusInfo.1)
                    .frame(width: 7, height: 7)
                    .shadow(color: statusInfo.1.opacity(0.45), radius: 3)
                Text("Freely")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(P.ink)
                Text("·")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(P.ink3)
                Text(statusInfo.0)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(P.ink2)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 4)

            // Live pill toggle
            Button {
                let target = !state.live
                if target && (state.voiceKeptLocal || state.voiceStaysLocal) {
                    liveTip = L10n.string("Live needs cloud voice; switch in Settings > Voice.")
                } else {
                    liveTip = nil
                }
                state.setLive(target)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: state.live ? "waveform.circle.fill" : "waveform")
                        .font(.system(size: 11, weight: .semibold))
                    Text(L10n.string("Live"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(state.live ? .white : P.ink)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(state.live ? Color.accentColor : Color.primary.opacity(0.07)))
                .overlay(Capsule().stroke(state.live ? Color.clear : Color.primary.opacity(0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help(L10n.string("Talk while it watches and acts"))
            .accessibilityLabel(L10n.string("Live mode"))

            // Shortcuts pill toggle
            Button {
                showShortcutsDrawer.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "command")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(L10n.string("Shortcuts"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(showShortcutsDrawer ? .white : P.ink)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(showShortcutsDrawer ? Color.accentColor : Color.primary.opacity(0.07)))
                .overlay(Capsule().stroke(showShortcutsDrawer ? Color.clear : Color.primary.opacity(0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("Shortcuts"))

            // Gear Settings button
            Button(action: openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(P.ink2)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                    .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("Settings"))
        }
    }

    // MARK: - Capsule Input Bar

    var capsuleInputBar: some View {
        let canSend = !state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            Button {
                state.listening ? state.stopListening() : state.startListening()
            } label: {
                ZStack {
                    Circle().fill(state.listening ? Color.accentColor : Color.primary.opacity(0.07))
                    Image(systemName: "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(state.listening ? .white : Color.accentColor)
                }
                .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.listening ? L10n.string("Stop listening") : L10n.string("Talk"))
            .help(String(format: L10n.string("Talk: hold %@"), state.companion.talk.display))

            TextField("Ask Freely to do something", text: $state.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(P.ink)
                .focused($askFocused)
                .onSubmit {
                    guard canSend else { return }
                    state.ask(state.draft)
                }

            Button {
                guard canSend else { return }
                state.ask(state.draft)
            } label: {
                ZStack {
                    Circle().fill(canSend ? Color.accentColor : Color.primary.opacity(0.08))
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(canSend ? .white : P.ink3)
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(L10n.string("Send"))
        }
        .padding(.horizontal, 7)
        .frame(height: 44)
        .background(Capsule().fill(P.surface.opacity(0.85)))
        .overlay(
            Capsule().stroke(
                askFocused ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.10),
                lineWidth: askFocused ? 1.5 : 0.75
            )
        )
        .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
    }

    // MARK: - On-Demand Drawers (Only Shown When Toggled / Active)

    var shortcutsDrawer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.string("Hold to talk"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(P.ink2)
                Spacer()
                ShortcutRecorder(
                    current: state.companion.talk,
                    others: [state.companion.open, state.companion.stop],
                    clearable: false
                ) { s in
                    if let s { state.companion.talk = s }
                }
            }
            Divider().opacity(0.35)
            HStack {
                Text(L10n.string("Open command box"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(P.ink2)
                Spacer()
                ShortcutRecorder(
                    current: state.companion.open,
                    others: [state.companion.talk, state.companion.stop],
                    clearable: true
                ) { state.companion.open = $0 }
            }
            Divider().opacity(0.35)
            HStack(spacing: 6) {
                Image(systemName: "computermouse.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor)
                Text(L10n.string("Middle-click: open / submit · Hold 0.65s: stop"))
                    .font(.system(size: 11))
                    .foregroundStyle(P.ink2)
                    .lineLimit(1)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(P.surface.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
    }

    func liveNoticeBar(_ tip: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.orange)
            Text(tip)
                .font(.system(size: 11))
                .foregroundStyle(P.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(L10n.string("Settings")) { openSettings() }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface.opacity(0.55)))
    }

    func activeTaskPill(_ t: TaskRecord) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(t.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(P.ink)
                .lineLimit(1)
            Spacer()
            Button { state.stop() } label: {
                Text(L10n.string("Stop"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.red))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.surface.opacity(0.55)))
    }

    func compactAnswerPill(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(P.ink)
                .lineLimit(3)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            Button { state.answer = nil } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(P.ink3)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.surface.opacity(0.55)))
    }

    var loginReminderPill: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.accentColor)
                Text(L10n.string("Turn on launch at login so Freely is ready after reboot"))
                    .font(.system(size: 11))
                    .foregroundStyle(P.ink2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    let ok = state.loginItem.set(true)
                    launchAtLogin = state.loginItem.isOn
                    launchError = state.loginItem.lastError
                    if ok && launchAtLogin {
                        state.loginReminderDismissed = true
                    }
                } label: {
                    Text(L10n.string("Enable"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
                Button {
                    state.loginReminderDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(P.ink3)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("Cancel"))
            }
            if let launchError {
                Text(launchError)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.red)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}
