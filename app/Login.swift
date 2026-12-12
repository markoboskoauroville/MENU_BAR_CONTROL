import AppKit
import ServiceManagement

enum Login {
    static let KEY = "startWithMac"
    static var wanted: Bool { (UserDefaults.standard.object(forKey: KEY) as? Bool) ?? true }
    static var status: SMAppService.Status { SMAppService.mainApp.status }
    static var isOn: Bool { status == .enabled }

    static func applyAtStart() {
        if wanted && status != .enabled { register() }
    }
    static func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: KEY)
        if on { register() } else {
            do { try SMAppService.mainApp.unregister() } catch { NSLog("[Login] unregister: %@", String(describing: error)) }
        }
    }
    static func register() {
        do { try SMAppService.mainApp.register() } catch { NSLog("[Login] register: %@", String(describing: error)) }
    }
    static var words: String {
        switch status {
        case .enabled: return "ON: starts with the Mac"
        case .requiresApproval: return "Waiting for your approval: System Settings, General, Login Items"
        case .notRegistered: return "OFF"
        case .notFound: return "macOS cannot find the app (it must be in Applications)"
        @unknown default: return "unknown"
        }
    }
    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
