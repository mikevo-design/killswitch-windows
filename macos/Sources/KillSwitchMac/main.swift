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
    private var chosenName = ""
    private let separator = SeparatorView()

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
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Kill Switch"
        window.backgroundColor = Palette.bg
        window.appearance = NSAppearance(named: .darkAqua)
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.center()

        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.wantsLayer = true
        logo.layer?.magnificationFilter = .nearest

        helpButton.target = self
        helpButton.action = #selector(toggleHelp)

        ipField.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        ipField.textColor = Palette.text
        ipField.backgroundColor = Palette.field
        ipField.isBezeled = true
        ipField.bezelStyle = .roundedBezel
        ipField.focusRingType = .none
        ipField.delegate = self
        vpn.target = self
        vpn.action = #selector(tunnelChanged)
        actionButton.target = self
        actionButton.action = #selector(primary)
        installButton.target = self
        installButton.action = #selector(install)
        removeButton.target = self
        removeButton.action = #selector(removeHelper)

        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: 520, height: 560))
        content.wantsLayer = true
        content.layer?.backgroundColor = Palette.bg.cgColor
        for view in [logo, titleLabel, tagline, helpButton, separator, kicker, connection, lamp, stateLabel, detail, vpnCaption, vpn, serverCaption, ipField, actionButton, errorLabel, installButton, removeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = true
            content.addSubview(view)
        }
        window.contentView = content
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
        rebuildVpnMenu()
        apply(last)
        rebuildStatusMenu()
        layoutWindow()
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
        let names = last.candidates.map(\.name)
        suppress = true
        vpn.removeAllItems()
        if names.count != 1 {
            vpn.addItem(withTitle: catalog.t("selectVpn"))
            vpn.lastItem?.representedObject = ""
        }
        for name in names {
            let up = last.candidates.first { $0.name == name }?.up != false
            vpn.addItem(withTitle: name + " · " + (up ? "Up" : "Down"))
            vpn.lastItem?.representedObject = name
        }
        let match = vpn.itemArray.firstIndex { ($0.representedObject as? String) == chosenName } ?? 0
        if !vpn.itemArray.isEmpty { vpn.selectItem(at: match) }
        suppress = false
        let several = names.count > 1
        vpn.isHidden = !several
        vpnCaption.isHidden = !several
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
            if !activeEndpoints.isEmpty { ipField.stringValue = activeEndpoints }
            suppress = false
        }
        rememberTunnel(response)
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
            connection.stringValue = connectionText(response)
            lamp.color = Palette.muted
        } else {
            stateLabel.stringValue = catalog.t("unknown")
            detail.stringValue = catalog.t("unknownDetail")
            connection.stringValue = connectionText(response)
            lamp.color = Palette.error
        }
        let message = !response.error.isEmpty && response.error != "KS:serviceMissing" ? response.error : response.monitorError
        var shown = catalog.present(message)
        if chosenName.isEmpty && response.ambiguous && response.vpnState == "UNSELECTED" && shown.isEmpty {
            shown = catalog.t("ambiguousVpn")
        }
        errorLabel.stringValue = service ? shown : ""
        errorLabel.isHidden = errorLabel.stringValue.isEmpty
        installButton.isHidden = service
        actionButton.isHidden = !service
        removeButton.isHidden = !service
        vpn.isEnabled = service && !busy
        ipField.isEnabled = !busy
        localBox.isEnabled = !busy
        updateButtons()
        updateMascot()
        rebuildStatusMenu()
        layoutWindow()
    }

    private func connectionText(_ response: IpcResponse) -> String {
        if chosenName.isEmpty {
            return response.vpnState == "MISSING" ? catalog.t("vpnMissing") : catalog.t("vpnUnselected")
        }
        if response.vpnState == "MISSING" { return chosenName + " · " + catalog.t("vpnMissing") }
        if response.vpnState == "DOWN" { return chosenName + " · " + catalog.t("vpnDown") }
        return chosenName
    }

    private func rememberTunnel(_ response: IpcResponse) {
        let names = response.candidates.map(\.name)
        if names.count == 1 {
            chosenName = names[0]
        } else if !chosenName.isEmpty && !names.contains(chosenName) {
            chosenName = names.contains(response.tunnel) ? response.tunnel : ""
        } else if chosenName.isEmpty && names.contains(response.tunnel) {
            chosenName = response.tunnel
        }
        if !dirty { activeTunnel = chosenName }
    }

    private func updateButtons() {
        installButton.style(.primary, title: catalog.t("installService"))
        removeButton.style(.quiet, title: catalog.t("removeHelper"))
        actionButton.isEnabled = !busy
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
        canon(ipField.stringValue) != canon(activeEndpoints) || chosenName != activeTunnel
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
        let tunnel = chosenName
        guard !tunnel.isEmpty else {
            showError(catalog.t("selectVpn"))
            return
        }
        do {
            let addresses = try Policy.parseEndpointList(ipField.stringValue)
            send(IpcRequest(cmd: "on", endpoints: addresses, allowLocalNetwork: true, tunnel: tunnel))
        } catch let error as PolicyError {
            switch error {
            case .invalidEndpoint(let token):
                showError(catalog.t("invalidIp", token))
            case .invalidTunnel:
                showError(catalog.t("selectVpn"))
            case .needEndpoint:
                showError(catalog.t("needIp"))
            }
        } catch {
            showError(catalog.t("needIp"))
        }
    }

    private func showError(_ text: String) {
        errorLabel.stringValue = text
        errorLabel.isHidden = text.isEmpty
        layoutWindow()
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
        chosenName = selectedTunnel()
        dirty = true
        connection.stringValue = chosenName.isEmpty ? catalog.t("vpnUnselected") : chosenName
        errorLabel.stringValue = ""
        errorLabel.isHidden = true
        updateButtons()
        layoutWindow()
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
    }

    private func layoutWindow() {
        let width: CGFloat = 520
        let pad: CGFloat = 32
        let x = pad
        let contentWidth = width - pad * 2
        logo.frame = NSRect(x: x, y: 8, width: 112, height: 100)
        titleLabel.frame = NSRect(x: 156, y: 18, width: 280, height: 34)
        tagline.preferredMaxLayoutWidth = 300
        tagline.frame = NSRect(x: 156, y: 54, width: 300, height: measured(tagline, width: 300))
        helpButton.frame = NSRect(x: width - pad - 28, y: 14, width: 28, height: 28)
        separator.frame = NSRect(x: pad, y: 118, width: contentWidth, height: 8)
        var y: CGFloat = 136
        let kickerHeight = measured(kicker, width: contentWidth)
        kicker.frame = NSRect(x: x, y: y, width: contentWidth, height: kickerHeight)
        y += kickerHeight + 6
        let connectionHeight = measured(connection, width: contentWidth)
        connection.frame = NSRect(x: x, y: y, width: contentWidth, height: connectionHeight)
        y += connectionHeight + 16
        let stateHeight = measured(stateLabel, width: contentWidth - 26)
        lamp.frame = NSRect(x: x, y: y + max(0, (stateHeight - 16) / 2), width: 16, height: 16)
        stateLabel.frame = NSRect(x: x + 26, y: y, width: contentWidth - 26, height: stateHeight)
        y += stateHeight + 8
        let detailHeight = measured(detail, width: contentWidth)
        detail.frame = NSRect(x: x, y: y, width: contentWidth, height: detailHeight)
        y += detailHeight + 16
        if !vpn.isHidden {
            let captionHeight = measured(vpnCaption, width: contentWidth)
            vpnCaption.frame = NSRect(x: x, y: y, width: contentWidth, height: captionHeight)
            y += captionHeight + 6
            vpn.frame = NSRect(x: x, y: y, width: contentWidth, height: 36)
            y += 44
        }
        let serverHeight = measured(serverCaption, width: contentWidth)
        serverCaption.frame = NSRect(x: x, y: y, width: contentWidth, height: serverHeight)
        y += serverHeight + 8
        ipField.frame = NSRect(x: x, y: y, width: contentWidth, height: 44)
        y += 58
        if !actionButton.isHidden {
            actionButton.frame = NSRect(x: x, y: y, width: contentWidth, height: 48)
            y += 60
        }
        if !errorLabel.isHidden {
            let errorHeight = measured(errorLabel, width: contentWidth)
            errorLabel.frame = NSRect(x: x, y: y, width: contentWidth, height: errorHeight)
            y += errorHeight + 10
        }
        if !installButton.isHidden {
            installButton.frame = NSRect(x: x, y: y, width: contentWidth, height: 44)
            y += 52
        }
        if !removeButton.isHidden {
            removeButton.frame = NSRect(x: x, y: y, width: contentWidth, height: 32)
            y += 40
        }
        y += 16
        window.setContentSize(NSSize(width: width, height: y))
    }

    private func measured(_ label: NSTextField, width: CGFloat) -> CGFloat {
        label.preferredMaxLayoutWidth = width
        let bounds = NSRect(x: 0, y: 0, width: width, height: 2000)
        let height = label.cell?.cellSize(forBounds: bounds).height ?? 20
        return max(18, ceil(height))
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
