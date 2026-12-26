import AppKit
import ServiceManagement

/// Opens the app when the user logs in. The system keeps this setting, so the app never stores its own copy:
/// it can also be changed in System Settings.
@MainActor
enum LoginItem {
    enum State { case off, on, needsApproval }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }
    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Only meaningful while the app finishes launching.
    static var startedThisLaunch: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
