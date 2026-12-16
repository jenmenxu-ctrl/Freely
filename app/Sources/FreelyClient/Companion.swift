import AppKit
import CoreAudio
import Foundation
import FreelyCore
import ServiceManagement

// MARK: - Copy the answer

/// Where Copy writes. The app uses the general pasteboard; tests use a fake.
public protocol PasteboardWriting: AnyObject {
    func write(_ text: String) -> Bool
}

public final class SystemPasteboard: PasteboardWriting {
    public init() {}
    public func write(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(text, forType: .string)
    }
}

public enum AnswerActions {
    /// Copy keeps the answer exactly as said (line breaks included).
    @discardableResult
    public static func copy(_ text: String, to pasteboard: PasteboardWriting) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        return pasteboard.write(t)
    }
}

// MARK: - Microphone choice

/// Lists audio input devices. Listing never opens a microphone.
public protocol AudioInputListing {
    func inputDevices() -> [AudioInputDevice]
}

public final class CoreAudioInputs: AudioInputListing {
    public init() {}

    public func inputDevices() -> [AudioInputDevice] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard Self.inputChannels(id) > 0, let uid = Self.string(id, kAudioDevicePropertyDeviceUID),
                  let name = Self.string(id, kAudioObjectPropertyName) else { return nil }
            return AudioInputDevice(id: id, uid: uid, name: name)
        }
    }

    static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr, let v = value else { return nil }
        return v.takeRetainedValue() as String
    }

    static func inputChannels(_ id: AudioDeviceID) -> Int {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioDevicePropertyScopeInput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

// MARK: - Launch at login

/// The login item switch. The app uses SMAppService.mainApp; tests use a fake.
public protocol LoginItemService: AnyObject {
    var state: LoginItemState { get }
    func register() throws
    func unregister() throws
}

public enum LoginItemState: Equatable { case off, on, needsApproval, unavailable }

public final class MainAppLoginItem: LoginItemService {
    public static let agentLabel = "ai.freely.app.login"
    private let bundleURL: URL
    private let launchAgentURL: URL
    private let useSMAppService: Bool
    private let allowTempBundle: Bool

    public init(
        bundleURL: URL = Bundle.main.bundleURL,
        launchAgentURL: URL? = nil,
        useSMAppService: Bool = true,
        allowTempBundle: Bool = false
    ) {
        self.bundleURL = bundleURL.standardizedFileURL
        self.launchAgentURL = launchAgentURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.agentLabel).plist")
        self.useSMAppService = useSMAppService
        self.allowTempBundle = allowTempBundle
    }

    private var isAppBundle: Bool {
        guard bundleURL.pathExtension == "app" else { return false }
        let p = bundleURL.path
        if p.hasPrefix("/Volumes/") || p.contains(".xctest") { return false }
        if !allowTempBundle {
            for prefix in ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"] where p.hasPrefix(prefix) {
                return false
            }
        }
        return true
    }

    private var agentExists: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    private func removeAgentIfPresent() {
        if agentExists {
            try? FileManager.default.removeItem(at: launchAgentURL)
        }
    }

    public var state: LoginItemState {
        if useSMAppService {
            switch SMAppService.mainApp.status {
            case .enabled: return .on
            case .requiresApproval: return .needsApproval
            case .notRegistered: return agentExists ? .on : .off
            case .notFound: return isAppBundle ? (agentExists ? .on : .off) : .unavailable
            @unknown default: return agentExists ? .on : .off
            }
        }
        return isAppBundle ? (agentExists ? .on : .off) : .unavailable
    }

    public func register() throws {
        if useSMAppService && SMAppService.mainApp.status != .notFound {
            do {
                try SMAppService.mainApp.register()
                removeAgentIfPresent()
                return
            } catch {
                guard isAppBundle else { throw error }
            }
        }
        guard isAppBundle else {
            throw NSError(domain: "ai.freely.app", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not running from an app bundle"])
        }
        let dir = launchAgentURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": Self.agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", bundleURL.path],
            "RunAtLoad": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentURL, options: .atomic)
    }

    public func unregister() throws {
        if agentExists {
            try FileManager.default.removeItem(at: launchAgentURL)
        }
        if useSMAppService {
            let s = SMAppService.mainApp.status
            if s == .enabled || s == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}

/// Launch at login, off by default: nothing is registered until the user
/// turns the Settings toggle on. The service is the source of truth.
public final class LaunchAtLogin {
    let service: LoginItemService
    public private(set) var lastError: String?

    public init(service: LoginItemService = MainAppLoginItem()) { self.service = service }

    public var isOn: Bool { service.state == .on || service.state == .needsApproval }

    /// One plain line for Settings, or nil when there is nothing to say.
    public var note: String? {
        if let lastError { return lastError }
        switch service.state {
        case .needsApproval: return L10n.string("Approve Freely in System Settings > General > Login Items.")
        case .unavailable: return L10n.string("Available once Freely runs as an app from its bundle.")
        default: return nil
        }
    }

    @discardableResult
    public func set(_ on: Bool) -> Bool {
        lastError = nil
        do {
            if on, !isOn { try service.register() }
            if !on, isOn { try service.unregister() }
            return true
        } catch {
            lastError = on ? L10n.string("Could not turn on launch at login.") : L10n.string("Could not turn off launch at login.")
            return false
        }
    }
}
