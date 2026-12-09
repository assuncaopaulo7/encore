import AppKit
import SwiftUI

final class PassthroughHostingView<V: View>: NSHostingView<V> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Transparent view over the status item that only reports the pointer entering and leaving.
final class HoverView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { onHover(true) }
    override func mouseExited(with e: NSEvent) { onHover(false) }
}

final class DropPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var panel: DropPanel!
    private var panelHost: NSHostingView<PanelView>!
    private let player = Player()
    private var clickMonitor: Any?
    private var lengthTimer: Timer?
    private var pillHost: NSView?
    private var pillGlass: NSView?

    /// (Re)builds the pill and panel backgrounds: Liquid Glass or the older materials.
    private func applyGlass() {
        pillGlass?.removeFromSuperview(); pillGlass = nil
        if let b = item.button, let host = pillHost,
           let g = Glass.pill(in: b.bounds, tint: NSColor(red: 0.122, green: 0.290, blue: 0.200, alpha: 0.8)) {
            b.addSubview(g, positioned: .below, relativeTo: host)
            pillGlass = g
        }
        panelHost.removeFromSuperview()
        panel.contentView = Glass.panel(panelHost, radius: 22, fallback: .hudWindow, dark: !Glass.on)
        player.objectWillChange.send()
    }

    private func showMenu() {
        let m = NSMenu()
        let header = NSMenuItem(title: "Menu bar", action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)
        for st in PillStyle.menuOrder {
            let i = NSMenuItem(title: st.title, action: #selector(pickStyle(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = st.rawValue
            i.state = player.style == st ? .on : .off
            i.indentationLevel = 1
            m.addItem(i)
        }
        m.addItem(.separator())
        if Glass.supported {
            let g = NSMenuItem(title: "Liquid Glass", action: #selector(toggleGlass), keyEquivalent: "")
            g.target = self; g.state = Glass.on ? .on : .off
            m.addItem(g)
            if Glass.on {
                for l in Glass.Level.allCases {
                    let i = NSMenuItem(title: l.title, action: #selector(pickLevel(_:)), keyEquivalent: "")
                    i.target = self; i.representedObject = l.rawValue
                    i.state = Glass.level == l ? .on : .off
                    i.indentationLevel = 1
                    m.addItem(i)
                }
            }
            m.addItem(.separator())
        }
        let q = NSMenuItem(title: "Quit Encore", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        m.addItem(q)
        item.menu = m
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func pickStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let st = PillStyle(rawValue: raw) { player.style = st }
    }

    @objc private func pickLevel(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let l = Glass.Level(rawValue: raw) { Glass.level = l; applyGlass() }
    }

    @objc private func toggleGlass() { Glass.on.toggle(); applyGlass() }

    // hover: the panel opens after a short dwell on the pill and closes once the pointer
    // has left both the pill and the panel; a click pins it open until you click elsewhere.
    private var overPill = false, overPanel = false, pinned = false
    private var hoverWork: DispatchWorkItem?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        pinned = true; openPanel(); return false
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let me = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "app.encore.menubar")
            .contains(where: { $0.processIdentifier != me.processIdentifier }) {
            DistributedNotificationCenter.default().postNotificationName(.init("app.encore.show"), object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil); return
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("app.encore.show"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pinned = true; self?.openPanel() }
        }
        Theme.registerClaudeFonts()

        item = NSStatusBar.system.statusItem(withLength: 40)
        if let b = item.button {
            b.superview?.layoutSubtreeIfNeeded()
            if let h = b.window?.frame.height, h > 0 { player.barHeight = h }
            b.title = ""
            b.target = self
            b.action = #selector(click)
            let host = PassthroughHostingView(rootView: PillView(p: player))
            host.frame = b.bounds; host.autoresizingMask = [.width, .height]
            b.addSubview(host)
            pillHost = host
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            let hover = HoverView(frame: b.bounds)
            hover.autoresizingMask = [.width, .height]
            hover.onHover = { [weak self] in self?.pillHover($0) }
            b.addSubview(hover)
        }

        panelHost = NSHostingView(rootView: PanelView(p: player, onHover: { [weak self] in self?.panelHover($0) }))
        panel = DropPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        applyGlass()

        player.onUpdate = { [weak self] in self?.update() }
        player.start()
        update()
    }

    private func update() {
        let w = ceil(NSHostingView(rootView: PillContent(p: player)).fittingSize.width) + 2
        if abs(item.length - w) > 0.5 {
            animateLength(to: w)
        }
        if panel.isVisible { layoutPanel() }
    }

    private func animateLength(to target: CGFloat, after delay: TimeInterval = 0, done: (() -> Void)? = nil) {
        lengthTimer?.invalidate()
        let start = item.length
        let t0 = CACurrentMediaTime() + delay
        let dur = 0.5
        lengthTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                let p = max(0, min(1, (CACurrentMediaTime() - t0) / dur))
                // a soft spring: settles fast, overshoots ~4% once (reduced motion: plain ease-out)
                let e = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    ? 1 - pow(1 - p, 3)
                    : 1 - exp(-7 * p) * cos(7 * p)
                self.item.length = start + (target - start) * e
                if p >= 1 {
                    self.item.length = target
                    t.invalidate()
                    done?()
                }
            }
        }
    }

    // MARK: hover + click

    private func pillHover(_ inside: Bool) {
        overPill = inside
        hoverWork?.cancel()
        if inside {
            guard !panel.isVisible else { return }
            schedule(0.03) { [weak self] in if self?.overPill == true { self?.openPanel() } }
        } else { scheduleClose() }
    }

    private func panelHover(_ inside: Bool) {
        overPanel = inside
        if inside { hoverWork?.cancel() } else { scheduleClose() }
    }

    private func scheduleClose() {
        guard !pinned else { return }
        schedule(0.1) { [weak self] in
            guard let self, !self.overPill, !self.overPanel, !self.pinned else { return }
            self.closePanel()
        }
    }

    private func schedule(_ delay: TimeInterval, _ f: @escaping () -> Void) {
        hoverWork?.cancel()
        let w = DispatchWorkItem(block: f)
        hoverWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Click: open and pin; a click on a hover-opened panel pins it; a click on a pinned one closes it.
    @objc private func click() {
        hoverWork?.cancel()
        if NSApp.currentEvent?.type == .rightMouseUp { closePanel(); showMenu(); return }
        // previous / play / next live at the pill's right end
        if let b = item.button, let e = NSApp.currentEvent, player.style.hasControls, player.running, !player.track.title.isEmpty {
            let x = b.convert(e.locationInWindow, from: nil).x
            let start = b.bounds.width - 1 - 3 - PillControls.width
            if x >= start {
                switch Int((x - start) / PillControls.slot) {
                case 0: player.previous()
                case 1: player.playPause()
                default: player.next()
                }
                return
            }
        }
        if panel.isVisible && pinned { closePanel(); return }
        pinned = true
        if !panel.isVisible { openPanel() }
    }

    private func openPanel() {
        player.panelOpen = true
        player.poll()
        layoutPanel()
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    private func closePanel() {
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        pinned = false
        player.panelOpen = false
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; panel.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            MainActor.assumeIsolated { if self?.player.panelOpen == false { self?.panel.orderOut(nil) } }
        })
    }

    private func layoutPanel() {
        guard let b = item.button, let bw = b.window else { return }
        let size = panelHost.fittingSize
        let anchor = bw.convertToScreen(b.convert(b.bounds, to: nil))
        let vis = (bw.screen ?? NSScreen.main!).visibleFrame
        var x = anchor.midX - size.width / 2
        x = min(max(x, vis.minX + 8), vis.maxX - size.width - 8)
        let y = max(min(anchor.minY, vis.maxY) - 6 - size.height, vis.minY + 8)
        let frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        if panel.isVisible && panel.frame.size != frame.size && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // grow or shrink from the top edge, smoothly
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}

// MARK: - `Encore --snapshot dir`: renders the pill and panel with whatever Spotify is playing

@MainActor
func snapshot(_ dir: String) async {
    Theme.registerClaudeFonts()
    let p = Player()
    p.barHeight = 30
    p.poll()
    for _ in 0..<40 where p.art == nil && p.running { try? await Task.sleep(nanoseconds: 100_000_000) }
    func render<V: View>(_ v: V, _ name: String) {
        let host = NSHostingView(rootView: v)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.appearance = NSAppearance(named: .darkAqua)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    let bar = Color(white: 0.16)
    let pw = NSHostingView(rootView: PillContent(p: p)).fittingSize.width + 2
    render(PillView(p: p).frame(width: pw, height: 30).padding(10).background(bar), "pill")
    render(PanelView(p: p).background(Color.black).clipShape(RoundedRectangle(cornerRadius: 14)).padding(20).background(Color(white: 0.3)), "panel")
    p.running = false
    render(PanelView(p: p).background(Color(white: 0.12)).clipShape(RoundedRectangle(cornerRadius: 14)).padding(20).background(Color(white: 0.3)), "panel-closed")
    render(PillView(p: p).frame(width: NSHostingView(rootView: PillContent(p: p)).fittingSize.width + 2, height: 30).padding(10).background(bar), "pill-closed")
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    let dir = args[i + 1]
    _ = NSApplication.shared
    Task { @MainActor in await snapshot(dir); exit(0) }
    RunLoop.main.run()
} else {
    let app = NSApplication.shared
    let delegate = MainActor.assumeIsolated { AppDelegate() }
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
