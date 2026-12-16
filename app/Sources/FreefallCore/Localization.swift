import Foundation
import ObjectiveC.runtime

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case es = "es"

    public var id: String { rawValue }

    public var nativeName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        }
    }
}

private final class LanguageBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let bundle = L10n.activeOverrideBundle() {
            return bundle.localizedString(forKey: key, value: value, table: tableName)
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}

/// Looks up UI copy in the active language's Localizable.strings (default: zh-Hans)
/// and installs a runtime Bundle.main override so SwiftUI Text("...") and L10n.string(...)
/// switch languages immediately without restarting the app.
public enum L10n {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var overrideBundle: Bundle?
    private nonisolated(unsafe) static var bundleSwizzled = false
    private nonisolated(unsafe) static var _currentLanguage: AppLanguage = .zhHans

    public static var currentLanguage: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return _currentLanguage
    }

    static func activeOverrideBundle() -> Bundle? {
        lock.lock()
        defer { lock.unlock() }
        return overrideBundle
    }

    @discardableResult
    public static func applySavedLanguage() -> AppLanguage {
        let saved = UserDefaults.standard.string(forKey: "appLanguage")
        let lang = saved.flatMap(AppLanguage.init(rawValue:)) ?? .zhHans
        setLanguage(lang)
        return lang
    }

    public static func setLanguage(_ lang: AppLanguage) {
        lock.lock()
        if !bundleSwizzled {
            object_setClass(Bundle.main, LanguageBundle.self)
            bundleSwizzled = true
        }
        _currentLanguage = lang
        if let path = Bundle.main.path(forResource: lang.rawValue, ofType: "lproj"),
           let b = Bundle(path: path) {
            overrideBundle = b
        } else {
            overrideBundle = nil
        }
        lock.unlock()

        UserDefaults.standard.set(lang.rawValue, forKey: "appLanguage")
        UserDefaults.standard.set([lang.rawValue], forKey: "AppleLanguages")
    }

    public static func string(_ key: String) -> String {
        let b = activeOverrideBundle() ?? Bundle.main
        return b.localizedString(forKey: key, value: key, table: nil)
    }
}
