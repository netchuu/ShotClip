import AppKit
import SwiftUI

@main
enum Main {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ShotStore!
    private var statusItem: NSStatusItem!
    private let panel = HistoryPanel()
    private let toast = Toast()
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance.
        let me = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains(where: { $0 != me }) {
            NSApp.terminate(nil)
            return
        }

        store = ShotStore(folder: ShotStore.systemScreenshotFolder())
        store.onNew = { [weak self] shots in self?.copy(shots) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "ShotClip")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        hotKey = HotKey { [weak self] in self?.togglePopover() }

        // Register as a login item once; afterwards the user's choice in the menu wins.
        let key = "loginItemConfigured"
        if !UserDefaults.standard.bool(forKey: key) {
            LoginItem.set(true)
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    private func copy(_ shots: [Shot]) {
        Clipboard.copy(shots.map(\.url))
        let text = shots.count == 1 ? "Copied to clipboard" : "Copied \(shots.count) screenshots"
        Task {
            let thumb = await Thumbnails.load(shots[0].url, maxPixels: 120)
            toast.show(image: thumb, text: text)
        }
    }

    @objc private func togglePopover() {
        if panel.isVisible { panel.dismiss(); return }
        // A fresh view each time, released on close, keeps idle memory low.
        panel.present(HistoryView(
            store: store,
            copy: { [weak self] shot in
                self?.copy([shot])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.panel.dismiss() }
            },
            openFolder: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.store.folder)
                self.panel.dismiss()
            }
        ), below: statusItem.button?.window?.frame)
    }
}

/// The history window: floats over everything, closes on Esc or when clicking elsewhere.
@MainActor
final class HistoryPanel: NSPanel, NSWindowDelegate {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 520),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        delegate = self
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    func windowDidResignKey(_ notification: Notification) { dismiss() }

    func present<V: View>(_ view: V, below anchor: NSRect?) {
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        let host = NSHostingView(rootView: view)
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        contentView = effect
        let size = host.fittingSize
        setContentSize(size)
        setFrameTopLeftPoint(origin(for: size, anchor: anchor))
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        contentView = nil // frees the SwiftUI tree and its thumbnails
    }

    /// Under the menu bar icon if it is visible, otherwise top-center of the screen with the mouse.
    private func origin(for size: NSSize, anchor: NSRect?) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let visible = screen.visibleFrame
        if let anchor, let anchorScreen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }),
           anchorScreen == screen, !isUnderNotch(anchor, on: screen) {
            let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
            return NSPoint(x: x, y: anchor.minY - 6)
        }
        return NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - 8)
    }

    private func isUnderNotch(_ rect: NSRect, on screen: NSScreen) -> Bool {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return false }
        return rect.midX > left.maxX && rect.midX < right.minX
    }
}

/// A small "Copied" capsule at the top right. Never takes focus or clicks.
@MainActor
final class Toast {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(image: CGImage?, text: String) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: ToastView(image: image, text: text))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.setContentSize(size)

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - size.width - 6, y: frame.maxY - 4))
        }

        hideWork?.cancel()
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }

        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let panel = self?.panel else { return }
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = 0 },
                                                     completionHandler: {
                    MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } }
                })
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}
