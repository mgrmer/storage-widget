import AppKit
import SwiftUI

private struct PanelFace: View {
    let disk: DiskSpace?
    let load: SystemLoad
    var vps: VPSStatus = .disabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        DiskCard(disk: disk, load: load, layout: .floating, vps: vps)
            .padding(.bottom, 46)
            .background(DiskBackground(level: disk?.level))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.13), lineWidth: 1))
    }
}

private final class DraggableFace: NSHostingView<PanelFace> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

final class FloatingPanel: NSPanel {
    private let face = DraggableFace(rootView: PanelFace(disk: nil, load: SystemLoad(cpu: nil, memory: nil)))

    init(menu: NSMenu, showHistory: @escaping () -> Void) {
        let frame = NSRect(x: 0, y: 0, width: 236, height: 194)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "Disk Space"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        face.sizingOptions = []
        face.frame = frame
        face.menu = menu
        contentView?.addSubview(face)

        // Keep the control above the draggable face so a press never starts a window drag.
        let history = NSHostingView(rootView:
            Button(action: showHistory) { HistoryLabel(layout: .floating) }
                .buttonStyle(.plain)
                .help("Show seven days of Mac hardware history")
        )
        history.sizingOptions = []
        history.frame = NSRect(x: 16, y: 12, width: frame.width - 32, height: 26)
        contentView?.addSubview(history)

        let more = NSButton(image: NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Disk Space menu")!,
                            target: self, action: #selector(openMenu))
        more.isBordered = false
        more.contentTintColor = .white.withAlphaComponent(0.8)
        more.toolTip = "Disk Space menu"
        more.frame = NSRect(x: frame.width - 39, y: frame.height - 38, width: 28, height: 28)
        contentView?.addSubview(more)

        if !setFrameUsingName("DiskSpacePanel"), let screen = NSScreen.main {
            let area = screen.visibleFrame
            setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - 18, y: area.maxY - 18))
        }
        setFrameAutosaveName("DiskSpacePanel")
    }

    func display(_ disk: DiskSpace?, load: SystemLoad, vps: VPSStatus) {
        face.rootView = PanelFace(disk: disk, load: load, vps: vps)
    }

    @objc private func openMenu(_ sender: NSButton) {
        face.menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: -3), in: sender)
    }
}
