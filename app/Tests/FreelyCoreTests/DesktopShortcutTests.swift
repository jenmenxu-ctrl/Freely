import Foundation
import Testing
import FreelyCore

struct DesktopShortcutTests {
    private func makeSandbox() throws -> (root: URL, desktop: URL, apps: URL, defaults: UserDefaults, suite: String) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("freely-shortcut-\(UUID().uuidString)", isDirectory: true)
        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        let apps = root.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        let suite = "freely.shortcut.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (root, desktop, apps, defaults, suite)
    }

    @Test func createsSymlinkOnFirstLaunchAndRespectsDeletion() throws {
        let s = try makeSandbox()
        defer {
            try? FileManager.default.removeItem(at: s.root)
            UserDefaults.standard.removePersistentDomain(forName: s.suite)
        }
        let appURL = s.apps.appendingPathComponent("Freely.app", isDirectory: true)
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)

        let created = DesktopShortcut.ensureOnLaunch(
            bundleURL: appURL,
            desktopURL: s.desktop,
            defaults: s.defaults,
            allowTempBundle: true
        )
        let linkURL = s.desktop.appendingPathComponent("Freely.app")
        #expect(created)
        #expect(s.defaults.bool(forKey: DesktopShortcut.defaultsKey))
        let dest = try FileManager.default.destinationOfSymbolicLink(atPath: linkURL.path)
        #expect(URL(fileURLWithPath: dest).standardizedFileURL == appURL.standardizedFileURL)

        // If user removes the Desktop shortcut later, do not force-recreate it.
        try FileManager.default.removeItem(at: linkURL)
        let recreated = DesktopShortcut.ensureOnLaunch(
            bundleURL: appURL,
            desktopURL: s.desktop,
            defaults: s.defaults,
            allowTempBundle: true
        )
        #expect(!recreated)
        #expect(!FileManager.default.fileExists(atPath: linkURL.path))
    }

    @Test func replacesDanglingSymlinkOnFirstLaunch() throws {
        let s = try makeSandbox()
        defer {
            try? FileManager.default.removeItem(at: s.root)
            UserDefaults.standard.removePersistentDomain(forName: s.suite)
        }
        let appURL = s.apps.appendingPathComponent("Freely.app", isDirectory: true)
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        let linkURL = s.desktop.appendingPathComponent("Freely.app")
        let missing = s.apps.appendingPathComponent("OldFreely.app")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: missing)

        let created = DesktopShortcut.ensureOnLaunch(
            bundleURL: appURL,
            desktopURL: s.desktop,
            defaults: s.defaults,
            allowTempBundle: true
        )
        #expect(created)
        let dest = try FileManager.default.destinationOfSymbolicLink(atPath: linkURL.path)
        #expect(URL(fileURLWithPath: dest).standardizedFileURL == appURL.standardizedFileURL)
    }

    @Test func skipsVolumesAndAlreadyDesktopBundles() throws {
        let s = try makeSandbox()
        defer {
            try? FileManager.default.removeItem(at: s.root)
            UserDefaults.standard.removePersistentDomain(forName: s.suite)
        }
        let dmgApp = URL(fileURLWithPath: "/Volumes/Freely/Freely.app")
        #expect(!DesktopShortcut.shouldCreate(for: dmgApp, desktopURL: s.desktop))
        #expect(!DesktopShortcut.ensureOnLaunch(bundleURL: dmgApp, desktopURL: s.desktop, defaults: s.defaults))
        #expect(!s.defaults.bool(forKey: DesktopShortcut.defaultsKey))

        let desktopApp = s.desktop.appendingPathComponent("Freely.app", isDirectory: true)
        #expect(!DesktopShortcut.shouldCreate(for: desktopApp, desktopURL: s.desktop))
        #expect(!DesktopShortcut.ensureOnLaunch(bundleURL: desktopApp, desktopURL: s.desktop, defaults: s.defaults, allowTempBundle: true))
        #expect(s.defaults.bool(forKey: DesktopShortcut.defaultsKey))
    }
}
