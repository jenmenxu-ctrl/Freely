import Foundation

/// Creates a Finder-clickable symlink to the `.app` bundle on the user's Desktop
/// on first launch, so users who move/run the app from `/Applications` or a
/// source build always have an obvious Desktop entry without duplicating files.
public enum DesktopShortcut {
    public static let defaultsKey = "desktopShortcutCreated"

    private static let excludedPrefixes = [
        "/Volumes/",
        "/tmp/",
        "/private/tmp/",
        "/var/folders/",
        "/private/var/folders/",
    ]

    public static func shouldCreate(for bundleURL: URL, desktopURL: URL) -> Bool {
        let appURL = bundleURL.standardizedFileURL
        guard appURL.pathExtension == "app" else { return false }
        let path = appURL.path
        if path.contains(".xctest") { return false }
        for prefix in excludedPrefixes where path.hasPrefix(prefix) {
            return false
        }
        return appURL.deletingLastPathComponent().standardizedFileURL != desktopURL.standardizedFileURL
    }

    @discardableResult
    public static func ensureOnLaunch(
        bundleURL: URL,
        desktopURL: URL? = nil,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        allowTempBundle: Bool = false
    ) -> Bool {
        guard let resolvedDesktop = (desktopURL ?? fileManager.urls(for: .desktopDirectory, in: .userDomainMask).first)?.standardizedFileURL else {
            return false
        }
        let appURL = bundleURL.standardizedFileURL
        if appURL.deletingLastPathComponent().standardizedFileURL == resolvedDesktop {
            defaults.set(true, forKey: defaultsKey)
            return false
        }
        if allowTempBundle {
            guard appURL.pathExtension == "app", !appURL.path.hasPrefix("/Volumes/") else { return false }
        } else {
            guard shouldCreate(for: appURL, desktopURL: resolvedDesktop) else { return false }
        }
        if defaults.bool(forKey: defaultsKey) {
            return false
        }
        let linkURL = resolvedDesktop.appendingPathComponent(appURL.lastPathComponent)
        if (try? fileManager.attributesOfItem(atPath: linkURL.path)) != nil {
            if fileManager.fileExists(atPath: linkURL.path) {
                defaults.set(true, forKey: defaultsKey)
                return false
            }
            try? fileManager.removeItem(at: linkURL)
        }
        do {
            try fileManager.createSymbolicLink(at: linkURL, withDestinationURL: appURL)
            defaults.set(true, forKey: defaultsKey)
            return true
        } catch {
            return false
        }
    }
}
