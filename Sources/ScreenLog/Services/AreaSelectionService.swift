import AppKit
import Carbon
import Foundation

@MainActor
final class AreaSelectionService {
    private var activeSession: SelectionSession?

    func selectArea(on displayID: UInt32) async -> RegionCaptureTarget? {
        guard let screen = DisplayLocator.screen(for: displayID) else {
            return nil
        }

        NSApp.activate(ignoringOtherApps: true)

        return await withCheckedContinuation { continuation in
            let session = SelectionSession(screen: screen) { [weak self] selection in
                self?.activeSession = nil

                guard let selection else {
                    continuation.resume(returning: nil)
                    return
                }

                continuation.resume(
                    returning: RegionCaptureTarget(displayID: displayID, rect: CodableRect(selection))
                )
            }

            activeSession = session
            session.present()
        }
    }
}

@MainActor
private final class SelectionSession {
    private let screen: NSScreen
    private let completion: (CGRect?) -> Void
    private lazy var window = SelectionOverlayWindow(screen: screen)

    init(screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        self.screen = screen
        self.completion = completion
    }

    func present() {
        let overlayView = SelectionOverlayView { [weak self] rect in
            self?.finish(with: rect)
        } onCancel: { [weak self] in
            self?.finish(with: nil)
        }

        window.contentView = overlayView
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(overlayView)
    }

    private func finish(with selection: CGRect?) {
        defer {
            window.orderOut(nil)
        }

        guard let selection else {
            completion(nil)
            return
        }

        let globalRect = window.convertToScreen(selection)
        let screenFrame = screen.frame
        let localRect = CGRect(
            x: globalRect.minX - screenFrame.minX,
            y: globalRect.minY - screenFrame.minY,
            width: globalRect.width,
            height: globalRect.height
        ).integral

        completion(localRect)
    }
}

private final class SelectionOverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        setFrame(screen.frame, display: true)
        level = .screenSaver
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    override var canBecomeKey: Bool { true }
}

private final class SelectionOverlayView: NSView {
    private let onComplete: (CGRect) -> Void
    private let onCancel: () -> Void
    private var dragStartPoint: CGPoint?
    private var dragCurrentPoint: CGPoint?

    init(onComplete: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()

        guard let selection else {
            return
        }

        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        context.clear(selection)
        NSColor.white.setStroke()
        let path = NSBezierPath(rect: selection)
        path.lineWidth = 2
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragStartPoint = point
        dragCurrentPoint = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragCurrentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true

        guard let selection, selection.width >= 8, selection.height >= 8 else {
            onCancel()
            return
        }

        onComplete(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            onCancel()
            return
        }

        super.keyDown(with: event)
    }

    private var selection: CGRect? {
        guard let dragStartPoint, let dragCurrentPoint else {
            return nil
        }

        return CGRect(
            x: min(dragStartPoint.x, dragCurrentPoint.x),
            y: min(dragStartPoint.y, dragCurrentPoint.y),
            width: abs(dragCurrentPoint.x - dragStartPoint.x),
            height: abs(dragCurrentPoint.y - dragStartPoint.y)
        )
    }
}
