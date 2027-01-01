import Foundation

/// Stops the Mac from going to sleep by itself while there is work to do. The screen may still turn off.
@MainActor
final class KeepAwake {
    private var activity: NSObjectProtocol?
    var isOn: Bool { activity != nil }

    func set(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Lumigrab is downloading")
        } else if !on, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }
}
