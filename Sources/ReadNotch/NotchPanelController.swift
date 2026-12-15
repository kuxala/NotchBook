import AppKit
import ReadNotchCore
import SwiftUI

/// Borderless, non-activating floating NSPanel that floats smoothly right beneath the top bezel / notch
/// on BOTH a MacBook physical notch display and an external monitor (e.g., 34" ultrawide).
/// Never blurs the screen and never steals focus from your IDE or terminal.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchPanelController {
    private let panel: NotchPanel
    private let engine: PlaybackEngine
    private var screenObserver: NSObjectProtocol?
    private var cursorPollTimer: Timer?
    private var lastDisplayID: CGDirectDisplayID?

    // Outer padding gives the Liquid Glass drop shadow & rim glow room without clipping
    static let shadowInsetX: CGFloat = 18
    static let shadowInsetBottom: CGFloat = 20
    static let shadowInsetTop: CGFloat = 6

    static let notchEarWidth: CGFloat = 56
    static let notchShoulderWidth: CGFloat = 12

    private let collapsedCardWidth: CGFloat = 204
    private let restingCardSize = CGSize(width: 472, height: 112)
    private let hoveredCardSize = CGSize(width: 472, height: 162)

    init(engine: PlaybackEngine, rootView: AnyView) {
        self.engine = engine

        let initialRect = NSRect(x: 0, y: 0, width: 508, height: 140)
        let panel = NotchPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = false

        let hosting = NSHostingView(rootView: rootView)
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        self.panel = panel

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reposition(animated: false)
            }
        }

        cursorPollTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.followActiveDisplayIfNeeded()
            }
        }
    }

    func show() {
        reposition(animated: false)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func updateLayout(animated: Bool = true) {
        reposition(animated: animated)
    }

    private func followActiveDisplayIfNeeded() {
        guard engine.preferences.displayMode == .activeScreen, !engine.isHovered else { return }
        guard let screen = resolveTargetScreen() else { return }
        if screen.displayID != lastDisplayID {
            reposition(animated: false)
        }
    }

    func resolveTargetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        switch engine.preferences.displayMode {
        case .activeScreen:
            let mouse = NSEvent.mouseLocation
            return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? screens.first
        case .mainScreen:
            return screens.first
        case .builtInNotch:
            return screens.first { $0.hasPhysicalNotch } ?? screens.first
        case .externalMonitor:
            return screens.first { !$0.hasPhysicalNotch } ?? screens.first
        }
    }

    private func reposition(animated: Bool) {
        guard let screen = resolveTargetScreen() else { return }
        lastDisplayID = screen.displayID

        let hasNotch = screen.hasPhysicalNotch
        let notchW = screen.physicalNotchWidth
        let notchH = hasNotch ? max(32, screen.safeAreaInsets.top) : 0

        engine.isOnPhysicalNotchScreen = hasNotch
        if hasNotch {
            engine.physicalNotchWidth = notchW
            engine.physicalNotchHeight = notchH
        }

        let frame: NSRect
        let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)

        if hasNotch {
            // MacBook Built-in Display: fuse seamlessly into the physical camera notch (zero double-notch!)
            if !engine.isExpanded {
                let totalW = notchW + Self.notchEarWidth * 2 + Self.notchShoulderWidth * 2
                let h = notchH
                frame = NSRect(
                    x: round(screen.frame.midX - totalW / 2.0),
                    y: round(screen.frame.maxY - h),
                    width: totalW,
                    height: h
                )
            } else {
                let cardSize = engine.isHovered ? hoveredCardSize : restingCardSize
                let panelW = cardSize.width + Self.notchShoulderWidth * 2 + Self.shadowInsetX * 2
                let panelH = notchH + cardSize.height + Self.shadowInsetBottom
                frame = NSRect(
                    x: round(screen.frame.midX - panelW / 2.0),
                    y: round(screen.frame.maxY - panelH),
                    width: panelW,
                    height: panelH
                )
            }
        } else if !engine.isExpanded {
            // External Monitor (34" ultrawide): sit STRICTLY inside the menu bar band — zero overlap on tabs
            let w = collapsedCardWidth
            let h = menuBarHeight
            frame = NSRect(
                x: round(screen.frame.midX - w / 2.0),
                y: round(screen.visibleFrame.maxY),
                width: w,
                height: h
            )
        } else {
            // External Monitor Expanded: floating Liquid Glass card right beneath the menu bar
            let cardSize = engine.isHovered ? hoveredCardSize : restingCardSize
            let panelW = cardSize.width + Self.shadowInsetX * 2
            let panelH = cardSize.height + Self.shadowInsetTop + Self.shadowInsetBottom
            let topAnchor = screen.visibleFrame.maxY - 4
            frame = NSRect(
                x: round(screen.frame.midX - panelW / 2.0),
                y: round(topAnchor - panelH),
                width: panelW,
                height: panelH
            )
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}

extension NSScreen {
    var hasPhysicalNotch: Bool {
        if #available(macOS 12.0, *) {
            return safeAreaInsets.top > 0
        }
        return false
    }

    var physicalNotchWidth: CGFloat {
        guard hasPhysicalNotch,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return 190 }
        let measured = frame.width - left.width - right.width
        return measured > 80 ? measured : 190
    }

    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
