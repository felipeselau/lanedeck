import AppKit
import SwiftUI

@MainActor
final class PanelController: NSObject, NSPopoverDelegate {
    private let model: WorkModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let actions: PanelActions
    private let companions: Companions
    private var live: Task<Void, Never>?
    private let rest = RestSchedule()

    init(model: WorkModel, companions: Companions, actions: PanelActions) {
        self.companions = companions
        self.model = model
        self.actions = actions
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        model.announce = { text in
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
        refreshIcon()
        rest.start(model: model, updates: companions.updates)
    }

    @objc private func toggle() { popover.isShown ? close() : show() }

    func close() { popover.performClose(nil) }

    func show() {
        guard let button = item.button, !popover.isShown else { return }
        model.panelOpened()
        let hosting = NSHostingController(rootView: PanelView(model: model, companions: companions, actions: actions))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        button.highlight(true)
        live = Task { [model] in
            await model.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                await model.tick()
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        live?.cancel()
        live = nil
        item.button?.highlight(false)
        popover.contentViewController = nil
        model.panelClosed()
    }

    private func refreshIcon() {
        withObservationTracking {
            let count = model.attentionCount
            item.button?.image = StatusIcon.image(needsAttention: count > 0)
            let state = StepText.attention(model)
            item.button?.setAccessibilityLabel("\(AppIdentity.name), \(state)")
            item.button?.toolTip = state
        } onChange: { [weak self] in
            Task { @MainActor in self?.refreshIcon() }
        }
    }
}
