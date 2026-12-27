import AppKit

/// Menu bar icon: template `sdcard` symbol, a red badge dot and a circular progress ring.
@MainActor
final class StatusItemController: NSObject {
    let item: NSStatusItem
    private let badge = CALayer()
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let onPrimaryAction: () -> Void
    private let menuProvider: () -> NSMenu

    init(onPrimaryAction: @escaping () -> Void, menuProvider: @escaping () -> NSMenu) {
        self.onPrimaryAction = onPrimaryAction
        self.menuProvider = menuProvider
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        guard let button = item.button else { return }
        let image = NSImage(systemSymbolName: "sdcard", accessibilityDescription: "Card Import")
        image?.isTemplate = true
        button.image = image
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Card Import"
        button.wantsLayer = true

        badge.backgroundColor = NSColor.systemRed.cgColor
        badge.cornerRadius = 4
        badge.isHidden = true

        for l in [track, ring] {
            l.fillColor = nil
            l.lineWidth = 2.5
            l.isHidden = true
        }
        track.strokeColor = NSColor.tertiaryLabelColor.cgColor
        ring.strokeColor = NSColor.controlAccentColor.cgColor
        ring.lineCap = .round
        ring.strokeEnd = 0

        button.layer?.addSublayer(track)
        button.layer?.addSublayer(ring)
        button.layer?.addSublayer(badge)
        layout()
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let isContextClick: Bool = {
            guard let event = NSApp.currentEvent else { return false }
            if event.type == .rightMouseUp || event.type == .rightMouseDown { return true }
            if event.type == .leftMouseUp && event.modifierFlags.contains(.control) { return true }
            return false
        }()

        if isContextClick {
            showContextMenu(from: sender)
        } else {
            onPrimaryAction()
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = menuProvider()
        let y = button.isFlipped ? button.bounds.maxY + 4 : button.bounds.minY - 4
        button.highlight(true)
        defer { button.highlight(false) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button)
    }

    private func layout() {
        guard let button = item.button else { return }
        let b = button.bounds
        guard b.width > 0 else { return }
        let flipped = button.layer?.isGeometryFlipped ?? button.isFlipped

        // Top-right badge dot (8x8, inset 2pt from top and right edges).
        let badgeY = flipped ? b.minY + 2 : b.maxY - 10
        badge.frame = CGRect(x: b.maxX - 10, y: badgeY, width: 8, height: 8)

        let d = min(b.width, b.height) - 6
        let center = CGPoint(x: b.midX, y: b.midY)
        // Start at 12 o'clock and sweep visually clockwise.
        // In flipped (+y down) layers, -π/2 is 12 o'clock and increasing angle
        // (`clockwise: false` in CoreGraphics's +y-up convention) sweeps clockwise visually.
        let startAngle: CGFloat = flipped ? -.pi / 2 : .pi / 2
        let endAngle: CGFloat = flipped ? startAngle + 2 * .pi : startAngle - 2 * .pi
        let path = CGMutablePath()
        path.addArc(center: center, radius: d / 2,
                    startAngle: startAngle, endAngle: endAngle, clockwise: !flipped)
        track.path = path
        ring.path = path
    }

    func setBadge(_ on: Bool) {
        layout()
        badge.isHidden = !on
    }

    /// Pass nil to hide the ring.
    func setProgress(_ fraction: Double?) {
        layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let fraction {
            track.isHidden = false
            ring.isHidden = false
            ring.strokeEnd = CGFloat(max(0, min(1, fraction)))
            item.button?.alphaValue = 1
            item.button?.contentTintColor = NSColor.labelColor.withAlphaComponent(0.4)
        } else {
            track.isHidden = true
            ring.isHidden = true
            item.button?.contentTintColor = nil
        }
        CATransaction.commit()
    }
}
