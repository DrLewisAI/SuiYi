import AppKit

@MainActor
final class LanguageBadge: NSPanel {
    private let titleLabel = NSTextField(labelWithString: "")
    private var dismissal: Task<Void, Never>?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init() {
        super.init(contentRect: .init(x: 0, y: 0, width: 80, height: 32),
                   styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = true
        titleLabel.isBordered = false
        titleLabel.alignment = .center
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .white
        let backdrop = NSView(frame: NSRect(x: 0,y: 0,width: 80,height: 32))
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor
        backdrop.layer?.cornerRadius = 9
        titleLabel.frame = NSRect(x: 0,y: 6,width: 80,height: 20)
        backdrop.addSubview(titleLabel)
        contentView = backdrop
    }
    func flash(_ text: String, at rect: NSRect) {
        dismissal?.cancel()
        titleLabel.stringValue = text
        let point = rect == .zero ? NSEvent.mouseLocation : rect.origin
        let frame = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = max(frame.minX+4,min(point.x-4,frame.maxX-84))
        let y = point.y > frame.minY+44 ? point.y-38 : min(frame.maxY-38,point.y+rect.height+6)
        setFrameOrigin(.init(x: x, y: y))
        orderFrontRegardless()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(720))
            if !Task.isCancelled { self?.orderOut(nil) }
        }
    }
    func dismiss() {
        dismissal?.cancel()
        orderOut(nil)
    }
}
