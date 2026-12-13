import SwiftUI

enum AppearanceMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the App struct to enable save-on-quit.
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure the app is properly activated for keyboard input,
        // especially when launched as an SPM executable without .app bundle.
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                if window.isMiniaturized {
                    window.deminiaturize(self)
                }
                window.makeKeyAndOrderFront(self)
                return false
            }
        }
        return true
    }

    /// Quit the app when the main window is closed — standard behaviour for
    /// single-window macOS apps (satisfies App Store Guideline 4.0 - Design).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Stop folder monitoring and release security-scoped resource.
        appState?.folderMonitor.stopMonitoring()
        // Synchronously save all data before the process exits.
        appState?.saveAllDataNow()
    }
}

@main
struct RobinMailApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = AppState()
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue

    private var selectedMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceMode) ?? .system
    }

    var body: some Scene {
        WindowGroup("RobinMail - No Worms. Just Contacts.") {
            MainView()
                .environmentObject(appState)
                .environmentObject(appState.folderMonitor)
                .onAppear {
                    applyAppearance()
                    appDelegate.appState = appState
                    appState.configurePersistence()
                }
                .onChange(of: appearanceMode) { _, _ in applyAppearance() }
        }
        .defaultSize(width: 1200, height: 700)
        .commands {
            // Suppress SwiftUI's default "New Window" to prevent duplicate windows.
            CommandGroup(replacing: .newItem) { }

            CommandMenu("Appearance") {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Button(mode.rawValue) {
                        appearanceMode = mode.rawValue
                    }
                    .keyboardShortcut(shortcut(for: mode), modifiers: [.command, .shift])
                }
            }

            CommandGroup(replacing: .help) {
                Button("RobinMail Manual") {
                    openManual()
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(appState.folderMonitor)
        }
    }

    private func applyAppearance() {
        NSApp.appearance = selectedMode.nsAppearance
    }

    private func openManual() {
        // Try Xcode bundle layout (Resources folder copied as folder resource)
        if let folderURL = Bundle.main.url(forResource: "Resources", withExtension: nil) {
            let manualURL = folderURL.appendingPathComponent("manual.html")
            if FileManager.default.fileExists(atPath: manualURL.path) {
                NSWorkspace.shared.open(manualURL)
                return
            }
        }

        // Try direct lookup in main bundle
        if let manualURL = Bundle.main.url(forResource: "manual", withExtension: "html") {
            NSWorkspace.shared.open(manualURL)
            return
        }

        // Fallback: try the executable's parent directory (SPM development builds)
        let executableURL = Bundle.main.executableURL?
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/RobinMail/Resources/manual.html")
        if let fallbackURL = executableURL,
           FileManager.default.fileExists(atPath: fallbackURL.path)
        {
            NSWorkspace.shared.open(fallbackURL)
        }
    }

    private func shortcut(for mode: AppearanceMode) -> KeyEquivalent {
        switch mode {
        case .system: "0"
        case .light: "1"
        case .dark: "2"
        }
    }
}
