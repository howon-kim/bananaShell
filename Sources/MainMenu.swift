import AppKit

/// The menu bar. Items without a target go to the focused view or window.
@MainActor enum MainMenu {
    static func install(in app: NSApplication, target: AnyObject) {
        let menu = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let submenu = submenu(title, items)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
            return submenu
        }

        let services = submenu("Services", [])
        _ = add("bananaShell", [
            item("About bananaShell", "orderFrontStandardAboutPanel:"),
            item("Check for Updates…", "checkForUpdates:", target: AppUpdates.shared),
            .separator(),
            item("Settings…", "showPromptSettings:", ",", target: target),
            .separator(),
            item("Keys…", "showKeys:", target: target),
            item("Theme Marketplace…", "showThemeMarketplace:", target: target),
            item("Extension Marketplace…", "showExtensionMarketplace:", target: target),
            .separator(),
            parent(services),
            .separator(),
            item("Hide bananaShell", "hide:", "h"),
            item("Hide Others", "hideOtherApplications:", "h", [.command, .option]),
            item("Show All", "unhideAllApplications:"),
            .separator(),
            item("Quit bananaShell", "terminate:", "q")
        ])

        let creation = CreationKeys.shared
        func create(_ name: String, _ action: String) -> NSMenuItem {
            item("New " + name, action, creation.key(name), creation.modifier(name).flags, target: target)
        }
        let notch = NotchTerminalKey.shared.current
        _ = add("Shell", [
            create("Terminal", "newTab:"),
            create("Page", "newPage:"),
            create("Group", "newGroup:"),
            item("New Window", "newWindow:", creation.windowKey, target: target),
            .separator(),
            item("Notch Terminal", "toggleNotchTerminal:", notch.menuKey, notch.flags, target: target),
            .separator(),
            item("Close Tab", "closeTab:", "w", target: target),
            item("Close Window", "performClose:", "w", [.command, .shift])
        ])

        _ = add("Edit", [
            item("Undo", "undo:", "z"),
            item("Redo", "redo:", "z", [.command, .shift]),
            .separator(),
            item("Cut", "cut:", "x"),
            item("Copy", "copy:", "c"),
            item("Paste", "paste:", "v"),
            item("Select All", "selectAll:", "a")
        ])

        let terminals = ShellTabShortcuts.keys.enumerated().map { index, key in
            let item = item("Terminal \(index + 1)", "selectTab:", key,
                            NavigationKeys.shared.modifier(.terminal).flags, target: target)
            item.tag = index
            return item
        }
        _ = add("View", [
            item("Next Tab", "nextTab:", "}", target: target),
            item("Previous Tab", "previousTab:", "{", target: target),
            parent(submenu("Go to Terminal", terminals)),
            .separator(),
            item("Dashboard", "showDashboard:", "d", [.command, .shift], target: target),
            item("Vertical Tabs", "toggleVerticalTabs:", target: target),
            .separator(),
            item("Enter Full Screen", "toggleFullScreen:", "f", [.command, .control])
        ])

        // AppKit lists the open windows at the end of this menu.
        let windows = add("Window", [
            item("Minimize", "performMiniaturize:", "m"),
            item("Zoom", "performZoom:"),
            .separator(),
            item("Bring All to Front", "arrangeInFront:")
        ])

        let help = add("Help", [
            link("bananaShell Guide", "https://github.com/howon-kim/bananaShell/blob/main/docs/GUIDE.md"),
            link("Report an Issue…", "https://github.com/howon-kim/bananaShell/issues")
        ])

        app.mainMenu = menu
        app.servicesMenu = services
        app.windowsMenu = windows
        app.helpMenu = help
    }

    /// Every item that performs `action`, including those in submenus.
    static func items(_ action: String) -> [NSMenuItem] {
        func search(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { item in
                (item.action == NSSelectorFromString(action) ? [item] : []) + (item.submenu.map(search) ?? [])
            }
        }
        return NSApp?.mainMenu.map(search) ?? []
    }

    /// The item that creates a group, page or terminal (see `CreationKeys.actions`).
    static func creationItem(_ name: String) -> NSMenuItem? {
        items(name == "Terminal" ? "newTab:" : "new" + name + ":").first
    }

    private static func item(_ title: String, _ action: String, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: NSSelectorFromString(action), keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }

    private static func link(_ title: String, _ address: String) -> NSMenuItem {
        let item = item(title, "open:", target: MenuLinks.shared)
        item.representedObject = URL(string: address)
        return item
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        return menu
    }

    private static func parent(_ submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }
}

/// Opens the web page of a Help menu item.
@MainActor private final class MenuLinks: NSObject {
    static let shared = MenuLinks()
    @objc func open(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }
}
