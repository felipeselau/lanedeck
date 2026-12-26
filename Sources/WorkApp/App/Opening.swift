import AppKit

enum Opening {
    static func showsPanel(isFirst: Bool, isByLogin: Bool, opensAtLogin: Bool) -> Bool { isFirst || !(isByLogin || opensAtLogin) }

    @MainActor static var isByLogin: Bool {
        NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
