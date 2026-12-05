import AppKit
import Foundation
import GuardCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let catalog = Catalog.shared
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private let work = DispatchQueue(label: "design.mikevo.killswitch.ui")
    private var timer: Timer?
    private var busy = false
    private var known = false
    private var protectionOn = false
    private var degraded = false
    private var service = false
    private var dirty = false
    private var suppress = false
    private var last = IpcResponse.serviceMissing()
    private var activeEndpoints = ""
    private var activeTunnel = ""
    private var activeLocal = true

    private let logo = NSImageView()
    private let titleLabel = makeLabel("KILL SWITCH", size: 26, weight: .bold, color: Palette.text, mono: true)
    private let tagline = makeLabel("", size: 13, weight: .regular, color: Palette.muted, mono: false)
    private let language = NSPopUpButton()
    private let helpButton = CommandButton(title: "?")
    private let kicker = makeLabel("", size: 12, weight: .bold, color: Palette.lime, mono: true)
    private let connection = makeLabel("", size: 16, weight: .semibold, color: Palette.text, mono: false)
    private let lamp = LampView()
    private let stateLabel = makeLabel("", size: 22, weight: .semibold, color: Palette.text, mono: false)
    private let detail = makeLabel("", size: 13, weight: .regular, color: Palette.muted, mono: false)
    private let vpnCaption = makeLabel("", size: 12, weight: .regular, color: Palette.muted, mono: false)
    private let vpn = NSPopUpButton()
    private let serverCaption = makeLabel("", size: 12, weight: .regular, color: Palette.muted, mono: false)
    private let ipField = NSTextField()
    private let localBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let actionButton = CommandButton(title: "")
    private let checkButton = CommandButton(title: "")
    private let meta = makeLabel("", size: 12, weight: .regular, color: Palette.muted, mono: false)
    private let serviceLabel = makeLabel("", size: 12, weight: .regular, color: Palette.muted, mono: false)
    private let errorLabel = makeLabel("", size: 12, weight: .regular, color: Palette.error, mono: false)
    private let installButton = CommandButton(title: "")
    private let removeButton = CommandButton(title: "")
    private let helpPopover = NSPopover()
    private let helpText = NSTextView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildWindow()
        buildStatusItem()
        reloadLanguage()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.poll() }
        refresh(background: false)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 720), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Kill Switch"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Palette.bg
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.center()

        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.wantsLayer = true
        logo.layer?.magnificationFilter = .nearest
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 108).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 108).isActive = true

        language.target = self
        language.action = #selector(languageChanged)
        helpButton.target = self
        helpButton.action = #selector(toggleHelp)
        helpButton.translatesAutoresizingMaskIntoConstraints = false
        helpButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        helpButton.heightAnchor.constraint(equalToConstant: 36).isActive = true

        ipField.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        ipField.textColor = Palette.text
        ipField.backgroundColor = Palette.field
        ipField.isBezeled = true
        ipField.bezelStyle = .roundedBezel
        ipField.focusRingType = .none
        ipField.delegate = self
        localBox.target = self
        localBox.action = #selector(markDirty)
        localBox.state = .on
        vpn.target = self
        vpn.action = #selector(tunnelChanged)
        actionButton.target = self
        actionButton.action = #selector(primary)
        checkButton.target = self
        checkButton.action = #selector(check)
        installButton.target = self
        installButton.action = #selector(install)
        removeButton.target = self
        removeButton.action = #selector(removeHelper)

        let titles = NSStackView(views: [titleLabel, tagline, language])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 4
        let header = NSStackView(views: [logo, titles, helpButton])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 16
        let stateRow = NSStackView(views: [lamp, stateLabel])
        stateRow.orientation = .horizontal
        stateRow.alignment = .centerY
        stateRow.spacing = 10

        let stack = NSStackView(views: [header, kicker, connection, stateRow, detail, vpnCaption, vpn, serverCaption, ipField, localBox, actionButton, checkButton, meta, serviceLabel, errorLabel, installButton, removeButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.detachesHiddenViews = true
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        for view in [vpn, ipField, actionButton, checkButton, installButton, removeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        actionButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        checkButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
        installButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        removeButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
        for label in [tagline, detail, meta, serviceLabel, errorLabel, connection] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 28),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -28),
        ])
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = document
        scroll.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = NSView()
        window.contentView?.addSubview(scroll)
        if let content = window.contentView {
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: content.topAnchor),
                scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                document.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            ])
        }
        helpText.isEditable = false
        helpText.isSelectable = true
        helpText.drawsBackground = false
        helpText.textColor = Palette.text
        helpText.font = .systemFont(ofSize: 13)
        helpText.textContainerInset = NSSize(width: 12, height: 12)
        let helpHost = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 280))
        helpText.frame = helpHost.bounds
        helpText.autoresizingMask = [.width, .height]
        helpHost.addSubview(helpText)
        helpPopover.contentSize = NSSize(width: 360, height: 280)
        helpPopover.behavior = .transient
        helpPopover.contentViewController = NSViewController()
        helpPopover.contentViewController?.view = helpHost
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = lampImage(Palette.muted)
        statusItem.menu = NSMenu()
    }

    private func reloadLanguage() {
        titleLabel.stringValue = "KILL SWITCH"
        tagline.stringValue = catalog.t("tagline")
        kicker.stringValue = catalog.t("kicker")
        vpnCaption.stringValue = catalog.t("vpnLabel")
        serverCaption.stringValue = catalog.t("server")
        ipField.placeholderString = catalog.t("example")
        ipField.setAccessibilityLabel(catalog.t("ipAccessible"))
        localBox.attributedTitle = NSAttributedString(string: catalog.t("allowLocal"), attributes: [
            .foregroundColor: Palette.text,
            .font: NSFont.systemFont(ofSize: 13),
        ])
        helpButton.style(.quiet, title: "?")
        helpButton.setAccessibilityLabel(catalog.t("about"))
        helpText.string = catalog.t("helpTitle") + "\n\n" + catalog.t("help")
        rebuildLanguageMenu()
        rebuildVpnMenu()
        apply(last)
        rebuildStatusMenu()
    }

    private func rebuildLanguageMenu() {
        language.removeAllItems()
        language.addItem(withTitle: catalog.t("auto"))
        language.lastItem?.representedObject = "auto"
        let names = ["en": "English", "ru": "Русский", "es": "Español", "zh": "中文"]
        for code in ["en", "ru", "es", "zh"] {
            language.addItem(withTitle: names[code] ?? code)
            language.lastItem?.representedObject = code
        }
        let index = language.itemArray.firstIndex { ($0.representedObject as? String) == catalog.preference } ?? 0
        language.selectItem(at: index)
        language.setAccessibilityLabel(catalog.t("language"))
    }

    private func rebuildVpnMenu() {
        let selected = dirty ? ((vpn.selectedItem?.representedObject as? String) ?? activeTunnel) : activeTunnel
        vpn.removeAllItems()
        vpn.addItem(withTitle: catalog.t("selectVpn"))
        vpn.lastItem?.representedObject = ""
        var names = last.candidates.map(\.name)
        if !last.tunnel.isEmpty && !names.contains(last.tunnel) { names.append(last.tunnel) }
        for name in names {
            let candidate = last.candidates.first { $0.name == name }
            var title = name
            if let candidate {
                title += candidate.up ? " · UP" : " · DOWN"
                if candidate.defaultRoute { title += " · default" }
            }
            vpn.addItem(withTitle: title)
            vpn.lastItem?.representedObject = name
        }
        let match = vpn.itemArray.firstIndex { ($0.representedObject as? String) == selected } ?? 0
        vpn.selectItem(at: match)
    }

    private func apply(_ response: IpcResponse) {
        last = response
        service = response.service && response.error != "KS:serviceMissing"
        known = response.state == "ON" || response.state == "OFF" || response.state == "DEGRADED"
        protectionOn = response.state == "ON"
        degraded = response.state == "DEGRADED"
        if service && !dirty {
            suppress = true
            activeEndpoints = response.endpoints.joined(separator: ",")
            activeTunnel = response.tunnel
            activeLocal = response.allowLocalNetwork
            ipField.stringValue = activeEndpoints
            localBox.state = activeLocal ? .on : .off
            suppress = false
        }
        rebuildVpnMenu()
        if !service {
            stateLabel.stringValue = catalog.t("setupTitle")
            detail.stringValue = catalog.t("setupDetail")
            connection.stringValue = catalog.t("vpnUnselected")
            lamp.color = Palette.error
        } else if known {
            stateLabel.stringValue = degraded ? catalog.t("incomplete") : (protectionOn ? catalog.t("on") : catalog.t("off"))
            detail.stringValue = protectionOn ? catalog.t("onDetail") : (degraded ? catalog.t("incompleteDetail") : catalog.t("offDetail"))
            lamp.color = degraded ? Palette.error : (protectionOn ? Palette.lime : NSColor.gray)
            connection.stringValue = connectionText(response)
        } else if response.error.isEmpty && response.monitorError.isEmpty {
            stateLabel.stringValue = catalog.t("checking")
            detail.stringValue = catalog.t("checkingDetail")
            connection.stringValue = catalog.t("vpnUnselected")
            lamp.color = Palette.muted
        } else {
            stateLabel.stringValue = catalog.t("unknown")
            detail.stringValue = catalog.t("unknownDetail")
            connection.stringValue = catalog.t("vpnUnselected")
            lamp.color = Palette.error
        }
        let others = response.others.isEmpty ? catalog.t("none") : response.others.joined(separator: ", ")
        meta.stringValue = response.tunnel.isEmpty ? catalog.t("metaMissing", others) : catalog.t("meta", response.tunnel, others)
        let automatic = response.automatic ? catalog.t("autoControlOn") : catalog.t("autoControlOff")
        serviceLabel.stringValue = (service ? catalog.t("serviceRunning") : catalog.t("serviceMissing")) + "\n" + automatic
        let message = !response.error.isEmpty && response.error != "KS:serviceMissing" ? response.error : response.monitorError
        var shown = catalog.present(message)
        if response.ambiguous && response.vpnState == "UNSELECTED" && shown.isEmpty { shown = catalog.t("ambiguousVpn") }
        errorLabel.stringValue = service ? shown : ""
        errorLabel.isHidden = errorLabel.stringValue.isEmpty
        installButton.isHidden = service
        actionButton.isHidden = !service
        checkButton.isHidden = !service
        removeButton.isHidden = !service
        vpn.isEnabled = service && !busy
        ipField.isEnabled = !busy
        localBox.isEnabled = !busy
        updateButtons()
        updateMascot()
        rebuildStatusMenu()
    }

    private func connectionText(_ response: IpcResponse) -> String {
        switch response.vpnState {
        case "UP":
            return response.tunnel.isEmpty ? catalog.t("vpnUp") : response.tunnel
        case "DOWN":
            return response.tunnel.isEmpty ? catalog.t("vpnDown") : response.tunnel + " · " + catalog.t("vpnDown")
        case "MISSING":
            return response.tunnel.isEmpty ? catalog.t("vpnMissing") : response.tunnel + " · " + catalog.t("vpnMissing")
        default:
            return catalog.t("vpnUnselected")
        }
    }

    private func updateButtons() {
        installButton.style(.primary, title: catalog.t("installService"))
        checkButton.style(.quiet, title: catalog.t("check"))
        removeButton.style(.quiet, title: catalog.t("removeHelper"))
        actionButton.isEnabled = !busy
        checkButton.isEnabled = !busy
        installButton.isEnabled = !busy
        removeButton.isEnabled = !busy
        if busy {
            actionButton.style(.quiet, title: catalog.t("wait"))
            return
        }
        if !known {
            actionButton.style(.primary, title: catalog.t("check"))
            return
        }
        if degraded || (protectionOn && fieldsDirty()) {
            actionButton.style(.primary, title: degraded ? catalog.t("restore") : catalog.t("applyIps"))
        } else if protectionOn {
            actionButton.style(.danger, title: catalog.t("disable"))
        } else {
            actionButton.style(.primary, title: catalog.t("enable"))
        }
    }

    private func fieldsDirty() -> Bool {
        canon(ipField.stringValue) != canon(activeEndpoints)
            || selectedTunnel() != activeTunnel
            || ((localBox.state == .on) != activeLocal)
    }

    private func updateMascot() {
        let frame: String
        if !service || degraded { frame = "bite" }
        else if protectionOn && last.vpnState == "UP" { frame = "ready" }
        else if protectionOn { frame = "snap" }
        else { frame = "release" }
        logo.image = image(frame) ?? image("logo")
        logo.setAccessibilityLabel(catalog.t("mascot"))
    }

    private func image(_ name: String) -> NSImage? {
        if name == "logo", let url = bundledResource("logo", "png"), let image = NSImage(contentsOf: url) { return image }
        guard let url = bundledResource(name, "png", subdirectory: "mascot") ?? bundledResource(name, "png"), let image = NSImage(contentsOf: url) else { return nil }
        return image
    }

    private func rebuildStatusMenu() {
        let menu = NSMenu()
        menu.addItem(item(catalog.t("showWindow"), #selector(showWindow)))
        menu.addItem(item(catalog.t("enable"), #selector(enableFromMenu)))
        menu.addItem(item(catalog.t("disable"), #selector(disableFromMenu)))
        menu.addItem(.separator())
        menu.addItem(item(catalog.t("exitUi"), #selector(quitUI)))
        statusItem.menu = menu
        let warning = !service || !known || degraded || last.vpnState == "MISSING" || !last.monitorError.isEmpty
        let color = warning ? Palette.error : (protectionOn ? Palette.lime : Palette.muted)
        statusItem.button?.image = lampImage(color)
        let label = catalog.t(warning ? "attention" : (protectionOn ? "on" : "off"))
        statusItem.button?.toolTip = "Kill Switch · " + label
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    private func poll() {
        if busy { return }
        refresh(background: true)
    }

    private func refresh(background: Bool) {
        work.async { [weak self] in
            let response = HelperClient.call(IpcRequest(cmd: "status"))
            DispatchQueue.main.async { self?.apply(response) }
        }
    }

    @objc private func primary() {
        guard !busy else { return }
        if !known { refresh(background: false); return }
        if protectionOn && !degraded && !fieldsDirty() {
            send(IpcRequest(cmd: "off"))
            return
        }
        send(IpcRequest(cmd: "on", endpoints: typedEndpoints(), allowLocalNetwork: localBox.state == .on, tunnel: selectedTunnel()))
    }

    @objc private func check() { refresh(background: false) }

    @objc private func enableFromMenu() {
        showWindow()
        if !protectionOn { primary() }
    }

    @objc private func disableFromMenu() {
        if protectionOn { send(IpcRequest(cmd: "off")) }
    }

    @objc private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitUI() { NSApp.terminate(nil) }

    @objc private func languageChanged() {
        let code = language.selectedItem?.representedObject as? String ?? "auto"
        catalog.select(code, save: true)
        reloadLanguage()
    }

    @objc private func tunnelChanged() {
        if suppress { return }
        dirty = true
        updateButtons()
    }

    @objc private func markDirty() {
        if suppress { return }
        dirty = true
        updateButtons()
    }

    @objc private func toggleHelp() {
        if helpPopover.isShown { helpPopover.performClose(nil); return }
        helpPopover.show(relativeTo: helpButton.bounds, of: helpButton, preferredEdge: .minY)
    }

    @objc private func install() {
        guard let script = bundledResource("install", "sh"), let helper = helperBinary() else {
            errorLabel.stringValue = catalog.t("installFailed")
            errorLabel.isHidden = false
            return
        }
        let uid = String(getuid())
        let prompt = catalog.t("adminPrompt")
        setBusy(true)
        work.async { [weak self] in
            let outcome: Result<IpcResponse, AdminFailure>
            do {
                _ = try AdminShell.run(script: script, arguments: ["install", helper.path, uid], prompt: prompt)
                outcome = .success(HelperClient.waitUntilAvailable())
            } catch let failure as AdminFailure {
                outcome = .failure(failure)
            } catch {
                outcome = .failure(.message(error.localizedDescription))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.setBusy(false)
                switch outcome {
                case .success(let response):
                    self.dirty = false
                    self.apply(response)
                case .failure(.cancelled):
                    self.errorLabel.stringValue = self.catalog.t("installCancelled")
                    self.errorLabel.isHidden = false
                case .failure(.message(let text)):
                    self.errorLabel.stringValue = self.catalog.present(text.hasPrefix("KS:") ? text : "KS:installFailed")
                    if !text.hasPrefix("KS:") && !text.isEmpty { self.errorLabel.stringValue = self.catalog.t("systemError") + "\n" + text }
                    self.errorLabel.isHidden = false
                }
            }
        }
    }

    @objc private func removeHelper() {
        guard !busy, let script = bundledResource("install", "sh") else { return }
        let alert = NSAlert()
        alert.messageText = catalog.t("removeHelper")
        alert.informativeText = catalog.t("removeDetail")
        alert.alertStyle = .warning
        alert.addButton(withTitle: catalog.t("removeHelper"))
        alert.addButton(withTitle: catalog.t("cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let prompt = catalog.t("adminPrompt")
        setBusy(true)
        work.async { [weak self] in
            let outcome: Result<Void, AdminFailure>
            do {
                _ = try AdminShell.run(script: script, arguments: ["uninstall"], prompt: prompt)
                outcome = .success(())
            } catch let failure as AdminFailure {
                outcome = .failure(failure)
            } catch {
                outcome = .failure(.message(error.localizedDescription))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.setBusy(false)
                switch outcome {
                case .success:
                    self.dirty = false
                    self.apply(.serviceMissing())
                case .failure(.cancelled):
                    self.errorLabel.stringValue = self.catalog.t("installCancelled")
                    self.errorLabel.isHidden = false
                case .failure(.message(let text)):
                    self.errorLabel.stringValue = text.isEmpty ? self.catalog.t("installFailed") : self.catalog.t("systemError") + "\n" + text
                    self.errorLabel.isHidden = false
                }
            }
        }
    }

    private func send(_ request: IpcRequest) {
        setBusy(true)
        work.async { [weak self] in
            let response = HelperClient.call(request)
            DispatchQueue.main.async {
                guard let self else { return }
                self.setBusy(false)
                if response.ok { self.dirty = false }
                self.apply(response)
            }
        }
    }

    private func setBusy(_ value: Bool) {
        busy = value
        updateButtons()
        vpn.isEnabled = service && !busy
        ipField.isEnabled = !busy
        localBox.isEnabled = !busy
    }

    private func selectedTunnel() -> String {
        vpn.selectedItem?.representedObject as? String ?? ""
    }

    private func typedEndpoints() -> [String] {
        canon(ipField.stringValue).split(separator: ",").map(String.init)
    }

    private func canon(_ text: String) -> String {
        text.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init).filter { !$0.isEmpty }.joined(separator: ",")
    }
}

extension AppDelegate: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if suppress { return }
        dirty = true
        updateButtons()
    }
}

private func makeLabel(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, mono: Bool) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.maximumNumberOfLines = 0
    label.lineBreakMode = .byWordWrapping
    label.preferredMaxLayoutWidth = 500
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

private func lampImage(_ color: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: 18, height: 18).fill()
        color.withAlphaComponent(0.35).setFill()
        NSBezierPath(rect: NSRect(x: 3, y: 3, width: 12, height: 12)).fill()
        color.setFill()
        NSBezierPath(rect: NSRect(x: 6, y: 6, width: 6, height: 6)).fill()
        return true
    }
    image.isTemplate = false
    return image
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
