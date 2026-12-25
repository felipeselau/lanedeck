import AppKit

@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        add(to: menu, title: AppIdentity.name, [
            NSMenuItem(title: L("Quit {app}"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ])
        add(to: menu, title: L("Edit"), [
            NSMenuItem(title: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: L("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"),
        ])
        add(to: menu, title: L("Window"), [
            NSMenuItem(title: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
        ])
        return menu
    }

    private static func add(to menu: NSMenu, title: String, _ items: [NSMenuItem]) {
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        let item = NSMenuItem()
        item.submenu = submenu
        menu.addItem(item)
    }
}
