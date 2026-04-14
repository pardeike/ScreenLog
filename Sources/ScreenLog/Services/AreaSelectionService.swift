import AppKit
import Carbon
import Foundation

@MainActor
final class AreaSelectionService {
    private var activeSession: SelectionSession?

    func selectArea(
        on displayID: UInt32,
        initialRect: CGRect? = nil,
        initialAspectRatioPreset: RegionAspectRatioPreset = .free
    ) async -> AreaSelectionResult? {
        guard let screen = DisplayLocator.screen(for: displayID) else {
            return nil
        }

        let snapshotImage = await DisplayLocator.snapshotImage(for: displayID)
        NSApp.activate(ignoringOtherApps: true)

        return await withCheckedContinuation { continuation in
            let session = SelectionSession(
                screen: screen,
                initialSelection: initialRect,
                snapshotImage: snapshotImage,
                initialAspectRatioPreset: initialAspectRatioPreset
            ) { [weak self] selection, aspectRatioPreset in
                self?.activeSession = nil

                let target = selection.map {
                    RegionCaptureTarget(displayID: displayID, rect: CodableRect($0))
                }

                continuation.resume(
                    returning: AreaSelectionResult(
                        target: target,
                        aspectRatioPreset: aspectRatioPreset
                    )
                )
            }

            activeSession = session
            session.present()
        }
    }
}

struct AreaSelectionResult: Sendable {
    var target: RegionCaptureTarget?
    var aspectRatioPreset: RegionAspectRatioPreset
}

@MainActor
private final class SelectionSession {
    private let screen: NSScreen
    private let initialSelection: CGRect?
    private let snapshotImage: CGImage?
    private let initialAspectRatioPreset: RegionAspectRatioPreset
    private let completion: (CGRect?, RegionAspectRatioPreset) -> Void
    private lazy var window = SelectionOverlayWindow(screen: screen)

    init(
        screen: NSScreen,
        initialSelection: CGRect?,
        snapshotImage: CGImage?,
        initialAspectRatioPreset: RegionAspectRatioPreset,
        completion: @escaping (CGRect?, RegionAspectRatioPreset) -> Void
    ) {
        self.screen = screen
        self.initialSelection = initialSelection
        self.snapshotImage = snapshotImage
        self.initialAspectRatioPreset = initialAspectRatioPreset
        self.completion = completion
    }

    func present() {
        let overlayView = SelectionOverlayView(
            screen: screen,
            snapshotImage: snapshotImage,
            initialSelection: initialSelection,
            initialAspectRatioPreset: initialAspectRatioPreset
        ) { [weak self] rect, aspectRatioPreset in
            self?.finish(with: rect, aspectRatioPreset: aspectRatioPreset)
        } onCancel: { [weak self] aspectRatioPreset in
            self?.finish(with: nil, aspectRatioPreset: aspectRatioPreset)
        }

        window.contentView = overlayView
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(overlayView)
    }

    private func finish(with selection: CGRect?, aspectRatioPreset: RegionAspectRatioPreset) {
        defer {
            window.orderOut(nil)
        }

        guard let selection else {
            completion(nil, aspectRatioPreset)
            return
        }

        let localRect = DisplayLocator.pixelAlignedRect(
            selection,
            scaleFactor: screen.backingScaleFactor
        )

        completion(localRect, aspectRatioPreset)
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
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    override var canBecomeKey: Bool { true }
}

private final class SelectionOverlayView: NSView {
    private enum DragHandle: CaseIterable {
        case topLeft
        case top
        case topRight
        case right
        case bottomRight
        case bottom
        case bottomLeft
        case left

        var isHorizontalEdge: Bool {
            self == .left || self == .right
        }

        var isVerticalEdge: Bool {
            self == .top || self == .bottom
        }
    }

    private enum Interaction {
        case none
        case pendingReplacement(anchor: CGPoint, startedAt: TimeInterval, previousRect: CGRect)
        case pendingResize(initialRect: CGRect, handle: DragHandle, startPoint: CGPoint)
        case drawing(anchor: CGPoint, previousRect: CGRect?)
        case moving(initialRect: CGRect, startPoint: CGPoint)
        case resizing(initialRect: CGRect, handle: DragHandle)

        var activeHandle: DragHandle? {
            switch self {
            case .pendingResize(_, let handle, _):
                return handle
            case .resizing(_, let handle):
                return handle
            default:
                return nil
            }
        }
    }

    private let snapshotImage: CGImage?
    private let onComplete: (CGRect, RegionAspectRatioPreset) -> Void
    private let onCancel: (RegionAspectRatioPreset) -> Void
    private let minimumSelectionSize: CGFloat = 8
    private let handleSize: CGFloat = 12
    private let loupeDiameter: CGFloat = 140
    private let loupePixelZoom: CGFloat = 6
    private let newSelectionHoldDuration: TimeInterval = 0.12
    private let newSelectionDragThreshold: CGFloat = 6
    private let handleDragThreshold: CGFloat
    private let displayScaleFactor: CGFloat
    private let displayID: UInt32

    private var interaction: Interaction = .none {
        didSet {
            needsDisplay = true
        }
    }

    private var aspectRatioPreset: RegionAspectRatioPreset
    private var trackingAreaRef: NSTrackingArea?

    private var selectionRect: CGRect? {
        didSet {
            okButton.isEnabled = isSelectionValid(selectionRect)
            needsDisplay = true
        }
    }

    private lazy var controlsContainer: NSVisualEffectView = {
        let view = NSVisualEffectView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.material = .hudWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        view.layer?.cornerCurve = .continuous
        return view
    }()

    private lazy var aspectRatioControl: NSSegmentedControl = {
        let control = NSSegmentedControl(
            labels: RegionAspectRatioPreset.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(aspectRatioChanged(_:))
        )
        control.translatesAutoresizingMaskIntoConstraints = false
        control.controlSize = .regular
        return control
    }()

    private lazy var cancelButton: NSButton = {
        let button = NSButton(title: "Cancel", target: self, action: #selector(cancelSelection))
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .rounded
        return button
    }()

    private lazy var okButton: NSButton = {
        let button = NSButton(title: "OK", target: self, action: #selector(confirmSelection))
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .rounded
        button.isEnabled = false
        return button
    }()

    init(
        screen: NSScreen,
        snapshotImage: CGImage?,
        initialSelection: CGRect?,
        initialAspectRatioPreset: RegionAspectRatioPreset,
        onComplete: @escaping (CGRect, RegionAspectRatioPreset) -> Void,
        onCancel: @escaping (RegionAspectRatioPreset) -> Void
    ) {
        self.snapshotImage = snapshotImage
        self.onComplete = onComplete
        self.onCancel = onCancel
        self.displayScaleFactor = screen.backingScaleFactor
        self.displayID = screen.displayID ?? DisplayLocator.mainDisplayID()
        self.handleDragThreshold = 1 / max(screen.backingScaleFactor, 1)
        self.aspectRatioPreset = initialAspectRatioPreset
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        setupControls()
        selectionRect = clampedInitialSelection(initialSelection)
        updateAspectRatioButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }

        let trackingAreaRef = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingAreaRef)
        self.trackingAreaRef = trackingAreaRef
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        drawBackground(in: context)

        if let selectionRect {
            drawSelection(selectionRect, in: context)
            drawInfoBadge(for: selectionRect)
        } else {
            drawEmptyHint()
        }

        if let activeHandle = interaction.activeHandle, let selectionRect {
            drawLoupe(for: activeHandle, in: selectionRect, context: context)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))

        if let selectionRect, let handle = handle(at: point, in: selectionRect) {
            interaction = .pendingResize(initialRect: selectionRect, handle: handle, startPoint: point)
        } else if let selectionRect, selectionRect.contains(point) {
            interaction = .moving(initialRect: selectionRect, startPoint: point)
        } else if let selectionRect {
            interaction = .pendingReplacement(
                anchor: point,
                startedAt: event.timestamp,
                previousRect: selectionRect
            )
        } else {
            selectionRect = CGRect(origin: point, size: .zero)
            interaction = .drawing(anchor: point, previousRect: nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))
        updateSelection(for: point, timestamp: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))
        updateSelection(for: point, timestamp: event.timestamp)

        switch interaction {
        case .drawing(_, let previousRect):
            if let selectionRect, !isSelectionValid(selectionRect) {
                self.selectionRect = previousRect
            }
        case .pendingReplacement, .pendingResize:
            break
        case .moving, .resizing, .none:
            if let selectionRect, !isSelectionValid(selectionRect) {
                self.selectionRect = nil
            }
        }

        interaction = .none
        updateCursor(for: point)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))
        updateCursor(for: point)
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = clampedPoint(convert(event.locationInWindow, from: nil))
        updateCursor(for: point)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case UInt16(kVK_Escape):
            onCancel(aspectRatioPreset)
        case UInt16(kVK_Return), UInt16(kVK_ANSI_KeypadEnter):
            confirmSelection()
        case UInt16(kVK_LeftArrow),
             UInt16(kVK_RightArrow),
             UInt16(kVK_UpArrow),
             UInt16(kVK_DownArrow):
            guard handleArrowKey(event) else {
                NSSound.beep()
                return
            }
        default:
            super.keyDown(with: event)
        }
    }

    @objc
    private func aspectRatioChanged(_ sender: NSSegmentedControl) {
        guard RegionAspectRatioPreset.allCases.indices.contains(sender.selectedSegment) else {
            return
        }

        let preset = RegionAspectRatioPreset.allCases[sender.selectedSegment]

        aspectRatioPreset = preset
        guard let ratio = preset.ratio, let selectionRect else {
            needsDisplay = true
            return
        }

        self.selectionRect = fittedRect(selectionRect, to: ratio)
    }

    @objc
    private func cancelSelection() {
        onCancel(aspectRatioPreset)
    }

    @objc
    private func confirmSelection() {
        guard let selectionRect, isSelectionValid(selectionRect) else {
            return
        }

        onComplete(
            DisplayLocator.pixelAlignedRect(selectionRect, scaleFactor: displayScaleFactor),
            aspectRatioPreset
        )
    }

    private func setupControls() {
        let buttonStack = NSStackView(views: [aspectRatioControl, cancelButton, okButton])
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 10

        addSubview(controlsContainer)
        controlsContainer.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            controlsContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            controlsContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24),

            buttonStack.leadingAnchor.constraint(equalTo: controlsContainer.leadingAnchor, constant: 14),
            buttonStack.trailingAnchor.constraint(equalTo: controlsContainer.trailingAnchor, constant: -14),
            buttonStack.topAnchor.constraint(equalTo: controlsContainer.topAnchor, constant: 12),
            buttonStack.bottomAnchor.constraint(equalTo: controlsContainer.bottomAnchor, constant: -12)
        ])
    }

    private func updateAspectRatioButtons() {
        aspectRatioControl.selectedSegment = RegionAspectRatioPreset.allCases.firstIndex(of: aspectRatioPreset) ?? 0
    }

    private func handleArrowKey(_ event: NSEvent) -> Bool {
        guard let delta = deltaForArrowKey(event.keyCode) else {
            return false
        }

        if interaction.activeHandle != nil {
            return nudgeActiveHandle(by: delta)
        }

        guard case .none = interaction else {
            return false
        }

        return nudgeSelection(by: delta)
    }

    private func deltaForArrowKey(_ keyCode: UInt16) -> CGPoint? {
        let step = 1 / max(displayScaleFactor, 1)

        switch keyCode {
        case UInt16(kVK_LeftArrow):
            return CGPoint(x: -step, y: 0)
        case UInt16(kVK_RightArrow):
            return CGPoint(x: step, y: 0)
        case UInt16(kVK_UpArrow):
            return CGPoint(x: 0, y: step)
        case UInt16(kVK_DownArrow):
            return CGPoint(x: 0, y: -step)
        default:
            return nil
        }
    }

    private func nudgeSelection(by delta: CGPoint) -> Bool {
        guard let selectionRect else {
            return false
        }

        let nudgedRect = clampedRect(selectionRect.offsetBy(dx: delta.x, dy: delta.y))
        guard nudgedRect != selectionRect else {
            return false
        }

        self.selectionRect = nudgedRect
        return true
    }

    private func nudgeActiveHandle(by delta: CGPoint) -> Bool {
        guard case .resizing = interaction, let selectionRect else {
            return false
        }

        guard let handle = interaction.activeHandle else {
            return false
        }

        let currentPoint = point(for: handle, in: selectionRect)
        let newPoint = clampedPoint(
            CGPoint(
                x: currentPoint.x + delta.x,
                y: currentPoint.y + delta.y
            )
        )

        guard newPoint != currentPoint else {
            return false
        }

        updateSelection(for: newPoint, timestamp: ProcessInfo.processInfo.systemUptime)
        return true
    }

    private func clampedInitialSelection(_ rect: CGRect?) -> CGRect? {
        guard let rect, !rect.isEmpty else {
            return nil
        }

        let standardizedRect = rect.standardized
        let width = min(standardizedRect.width, bounds.width)
        let height = min(standardizedRect.height, bounds.height)
        let clampedOrigin = CGPoint(
            x: min(max(standardizedRect.minX, bounds.minX), bounds.maxX - width),
            y: min(max(standardizedRect.minY, bounds.minY), bounds.maxY - height)
        )

        let clamped = DisplayLocator.pixelAlignedRect(
            CGRect(origin: clampedOrigin, size: CGSize(width: width, height: height)),
            scaleFactor: displayScaleFactor
        )
        return isSelectionValid(clamped) ? clamped : nil
    }

    private func drawBackground(in context: CGContext) {
        if let snapshotImage {
            context.draw(snapshotImage, in: bounds)
        } else {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
        }

        let overlayPath = NSBezierPath(rect: bounds)
        if let selectionRect {
            overlayPath.append(NSBezierPath(rect: selectionRect))
            overlayPath.windingRule = .evenOdd
        }

        NSColor.black.withAlphaComponent(0.5).setFill()
        overlayPath.fill()
    }

    private func drawSelection(_ rect: CGRect, in context: CGContext) {
        let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)

        NSColor.white.withAlphaComponent(0.15).setFill()
        NSBezierPath(rect: insetRect).fill()

        NSColor.systemBlue.setStroke()
        let outline = NSBezierPath(rect: insetRect)
        outline.lineWidth = 2
        outline.stroke()

        for handleRect in handleRects(for: rect).values {
            let path = NSBezierPath(roundedRect: handleRect, xRadius: 3, yRadius: 3)
            NSColor.white.setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.35).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        context.saveGState()
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.25).cgColor)
        context.setLineWidth(1)
        context.beginPath()
        context.move(to: CGPoint(x: rect.midX, y: rect.minY))
        context.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        context.move(to: CGPoint(x: rect.minX, y: rect.midY))
        context.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        context.strokePath()
        context.restoreGState()
    }

    private func drawInfoBadge(for rect: CGRect) {
        let pixelRect = DisplayLocator.captureSourcePixelRect(for: rect, displayID: displayID)
        let text = "\(pixelRect.size.formatted) px  @ \(pixelRect.formattedOrigin)"

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .left

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraphStyle
        ]

        let attributed = NSAttributedString(string: text, attributes: attributes)
        let textSize = attributed.size()
        let badgeRect = badgeRect(for: rect, contentSize: textSize)

        let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.78).setFill()
        badgePath.fill()

        attributed.draw(at: CGPoint(x: badgeRect.minX + 10, y: badgeRect.minY + 7))
    }

    private func badgeRect(for rect: CGRect, contentSize: CGSize) -> CGRect {
        let badgeWidth = contentSize.width + 20
        let badgeHeight = contentSize.height + 14
        let preferredX = rect.minX
        let preferredY = rect.maxY + 12

        let x = min(max(preferredX, bounds.minX + 12), bounds.maxX - badgeWidth - 12)
        let y: CGFloat

        if preferredY + badgeHeight <= bounds.maxY - 12 {
            y = preferredY
        } else {
            y = max(bounds.minY + 12, rect.maxY - badgeHeight - 12)
        }

        return CGRect(x: x, y: y, width: badgeWidth, height: badgeHeight)
    }

    private func drawEmptyHint() {
        let text = "Drag to draw a capture area, then adjust handles and confirm."
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9)
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let size = attributed.size()
        let point = CGPoint(
            x: bounds.midX - size.width / 2,
            y: max(bounds.midY - size.height / 2, controlsContainer.frame.maxY + 28)
        )
        attributed.draw(at: point)
    }

    private func drawLoupe(for handle: DragHandle, in rect: CGRect, context: CGContext) {
        guard let snapshotImage else {
            return
        }

        let handlePoint = point(for: handle, in: rect)
        let loupeRect = loupeRect(around: handlePoint)
        let focusPixel = loupeFocusPixel(for: handle, in: rect, image: snapshotImage)

        context.saveGState()
        let clipPath = CGPath(ellipseIn: loupeRect, transform: nil)
        context.addPath(clipPath)
        context.clip()

        context.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        context.fill(loupeRect)
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.setAllowsAntialiasing(false)

        context.translateBy(
            x: loupeRect.midX - (focusPixel.x * loupePixelZoom),
            y: loupeRect.midY - (focusPixel.y * loupePixelZoom)
        )
        context.scaleBy(x: loupePixelZoom, y: loupePixelZoom)
        context.draw(
            snapshotImage,
            in: CGRect(
                x: 0,
                y: 0,
                width: snapshotImage.width,
                height: snapshotImage.height
            )
        )

        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(1)
        let crosshairSpan: CGFloat = 3
        context.beginPath()
        context.move(to: CGPoint(x: focusPixel.x - crosshairSpan, y: focusPixel.y))
        context.addLine(to: CGPoint(x: focusPixel.x + crosshairSpan, y: focusPixel.y))
        context.move(to: CGPoint(x: focusPixel.x, y: focusPixel.y - crosshairSpan))
        context.addLine(to: CGPoint(x: focusPixel.x, y: focusPixel.y + crosshairSpan))
        context.strokePath()
        context.restoreGState()

        let border = NSBezierPath(ovalIn: loupeRect)
        NSColor.white.withAlphaComponent(0.9).setStroke()
        border.lineWidth = 3
        border.stroke()
    }

    private func loupeRect(around point: CGPoint) -> CGRect {
        let offset: CGFloat = 30
        let prefersLeftSide = point.x + loupeDiameter + offset > bounds.maxX - 12
        let prefersBelow = point.y + loupeDiameter + offset > bounds.maxY - 12

        let originX = prefersLeftSide
            ? max(bounds.minX + 12, point.x - loupeDiameter - offset)
            : min(bounds.maxX - loupeDiameter - 12, point.x + offset)
        let originY = prefersBelow
            ? max(controlsContainer.frame.maxY + 18, point.y - loupeDiameter - offset)
            : min(bounds.maxY - loupeDiameter - 12, point.y + offset)

        return CGRect(x: round(originX), y: round(originY), width: loupeDiameter, height: loupeDiameter)
    }

    private func handleRects(for rect: CGRect) -> [DragHandle: CGRect] {
        let half = handleSize / 2

        return [
            .topLeft: visibleHandleRect(centeredAt: CGPoint(x: rect.minX, y: rect.maxY), halfSize: half),
            .top: visibleHandleRect(centeredAt: CGPoint(x: rect.midX, y: rect.maxY), halfSize: half),
            .topRight: visibleHandleRect(centeredAt: CGPoint(x: rect.maxX, y: rect.maxY), halfSize: half),
            .right: visibleHandleRect(centeredAt: CGPoint(x: rect.maxX, y: rect.midY), halfSize: half),
            .bottomRight: visibleHandleRect(centeredAt: CGPoint(x: rect.maxX, y: rect.minY), halfSize: half),
            .bottom: visibleHandleRect(centeredAt: CGPoint(x: rect.midX, y: rect.minY), halfSize: half),
            .bottomLeft: visibleHandleRect(centeredAt: CGPoint(x: rect.minX, y: rect.minY), halfSize: half),
            .left: visibleHandleRect(centeredAt: CGPoint(x: rect.minX, y: rect.midY), halfSize: half)
        ]
    }

    private func visibleHandleRect(centeredAt center: CGPoint, halfSize: CGFloat) -> CGRect {
        let baseRect = CGRect(
            x: center.x - halfSize,
            y: center.y - halfSize,
            width: handleSize,
            height: handleSize
        )

        let visibleX = min(max(baseRect.minX, bounds.minX), bounds.maxX - handleSize)
        let visibleY = min(max(baseRect.minY, bounds.minY), bounds.maxY - handleSize)

        return CGRect(x: visibleX, y: visibleY, width: handleSize, height: handleSize)
    }

    private func handle(at point: CGPoint, in rect: CGRect) -> DragHandle? {
        handleRects(for: rect).first { $0.value.insetBy(dx: -4, dy: -4).contains(point) }?.key
    }

    private func point(for handle: DragHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft:
            CGPoint(x: rect.minX, y: rect.maxY)
        case .top:
            CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight:
            CGPoint(x: rect.maxX, y: rect.maxY)
        case .right:
            CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight:
            CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom:
            CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft:
            CGPoint(x: rect.minX, y: rect.minY)
        case .left:
            CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    private func updateSelection(for point: CGPoint, timestamp: TimeInterval) {
        switch interaction {
        case .none:
            break
        case .pendingReplacement(let anchor, let startedAt, let previousRect):
            let elapsed = timestamp - startedAt
            let dragDistance = hypot(point.x - anchor.x, point.y - anchor.y)
            guard elapsed >= newSelectionHoldDuration, dragDistance >= newSelectionDragThreshold else {
                break
            }

            interaction = .drawing(anchor: anchor, previousRect: previousRect)
            selectionRect = rectFrom(anchor: anchor, currentPoint: point, aspectRatio: aspectRatioPreset.ratio)
        case .pendingResize(let initialRect, let handle, let startPoint):
            let dragDistance = hypot(point.x - startPoint.x, point.y - startPoint.y)
            guard dragDistance >= handleDragThreshold else {
                break
            }

            interaction = .resizing(initialRect: initialRect, handle: handle)
            selectionRect = resizedRect(initialRect: initialRect, handle: handle, currentPoint: point)
        case .drawing(let anchor, _):
            selectionRect = rectFrom(anchor: anchor, currentPoint: point, aspectRatio: aspectRatioPreset.ratio)
        case .moving(let initialRect, let startPoint):
            selectionRect = movedRect(initialRect: initialRect, startPoint: startPoint, currentPoint: point)
        case .resizing(let initialRect, let handle):
            selectionRect = resizedRect(initialRect: initialRect, handle: handle, currentPoint: point)
        }
    }

    private func loupeFocusPixel(for handle: DragHandle, in rect: CGRect, image: CGImage) -> CGPoint {
        let minX = interiorPixelIndex(atOrAfter: rect.minX)
        let maxX = interiorPixelIndex(atOrBefore: rect.maxX)
        let minY = interiorPixelIndex(atOrAfter: rect.minY)
        let maxY = interiorPixelIndex(atOrBefore: rect.maxY)

        let middleX = nearestInteriorPixelIndex(around: rect.midX, minIndex: minX, maxIndex: maxX)
        let middleY = nearestInteriorPixelIndex(around: rect.midY, minIndex: minY, maxIndex: maxY)

        let pixelIndex: CGPoint = switch handle {
        case .topLeft:
            CGPoint(x: minX, y: maxY)
        case .top:
            CGPoint(x: middleX, y: maxY)
        case .topRight:
            CGPoint(x: maxX, y: maxY)
        case .right:
            CGPoint(x: maxX, y: middleY)
        case .bottomRight:
            CGPoint(x: maxX, y: minY)
        case .bottom:
            CGPoint(x: middleX, y: minY)
        case .bottomLeft:
            CGPoint(x: minX, y: minY)
        case .left:
            CGPoint(x: minX, y: middleY)
        }

        return CGPoint(
            x: min(max(pixelIndex.x + 0.5, 0.5), CGFloat(image.width) - 0.5),
            y: min(max(pixelIndex.y + 0.5, 0.5), CGFloat(image.height) - 0.5)
        )
    }

    private func interiorPixelIndex(atOrAfter pointValue: CGFloat) -> CGFloat {
        ceil((pointValue * displayScaleFactor) - 0.5)
    }

    private func interiorPixelIndex(atOrBefore pointValue: CGFloat) -> CGFloat {
        floor((pointValue * displayScaleFactor) - 0.5)
    }

    private func nearestInteriorPixelIndex(around pointValue: CGFloat, minIndex: CGFloat, maxIndex: CGFloat) -> CGFloat {
        min(max(round((pointValue * displayScaleFactor) - 0.5), minIndex), maxIndex)
    }

    private func rectFrom(anchor: CGPoint, currentPoint: CGPoint, aspectRatio: CGFloat?) -> CGRect {
        let dx = currentPoint.x - anchor.x
        let dy = currentPoint.y - anchor.y
        let horizontalSign: CGFloat = dx >= 0 ? 1 : -1
        let verticalSign: CGFloat = dy >= 0 ? 1 : -1

        let maxWidth = horizontalSign >= 0 ? bounds.maxX - anchor.x : anchor.x - bounds.minX
        let maxHeight = verticalSign >= 0 ? bounds.maxY - anchor.y : anchor.y - bounds.minY

        var width = min(abs(dx), maxWidth)
        var height = min(abs(dy), maxHeight)

        if let aspectRatio {
            if height == 0 || width / max(height, 0.0001) > aspectRatio {
                height = width / aspectRatio
            } else {
                width = height * aspectRatio
            }

            if width > maxWidth {
                width = maxWidth
                height = width / aspectRatio
            }

            if height > maxHeight {
                height = maxHeight
                width = height * aspectRatio
            }
        }

        let endPoint = CGPoint(
            x: anchor.x + (width * horizontalSign),
            y: anchor.y + (height * verticalSign)
        )

        return clampedRect(
            CGRect(
            x: min(anchor.x, endPoint.x),
            y: min(anchor.y, endPoint.y),
            width: abs(endPoint.x - anchor.x),
            height: abs(endPoint.y - anchor.y)
            )
        )
    }

    private func movedRect(initialRect: CGRect, startPoint: CGPoint, currentPoint: CGPoint) -> CGRect {
        var rect = initialRect.offsetBy(
            dx: currentPoint.x - startPoint.x,
            dy: currentPoint.y - startPoint.y
        )

        if rect.minX < bounds.minX {
            rect.origin.x = bounds.minX
        }
        if rect.maxX > bounds.maxX {
            rect.origin.x = bounds.maxX - rect.width
        }
        if rect.minY < bounds.minY {
            rect.origin.y = bounds.minY
        }
        if rect.maxY > bounds.maxY {
            rect.origin.y = bounds.maxY - rect.height
        }

        return clampedRect(rect)
    }

    private func resizedRect(initialRect: CGRect, handle: DragHandle, currentPoint: CGPoint) -> CGRect {
        if let aspectRatio = aspectRatioPreset.ratio {
            switch handle {
            case .topLeft:
                return rectFrom(anchor: CGPoint(x: initialRect.maxX, y: initialRect.minY), currentPoint: currentPoint, aspectRatio: aspectRatio)
            case .topRight:
                return rectFrom(anchor: CGPoint(x: initialRect.minX, y: initialRect.minY), currentPoint: currentPoint, aspectRatio: aspectRatio)
            case .bottomRight:
                return rectFrom(anchor: CGPoint(x: initialRect.minX, y: initialRect.maxY), currentPoint: currentPoint, aspectRatio: aspectRatio)
            case .bottomLeft:
                return rectFrom(anchor: CGPoint(x: initialRect.maxX, y: initialRect.maxY), currentPoint: currentPoint, aspectRatio: aspectRatio)
            case .left:
                return resizedHorizontalEdge(initialRect: initialRect, currentPoint: currentPoint, movingLeftEdge: true, aspectRatio: aspectRatio)
            case .right:
                return resizedHorizontalEdge(initialRect: initialRect, currentPoint: currentPoint, movingLeftEdge: false, aspectRatio: aspectRatio)
            case .top:
                return resizedVerticalEdge(initialRect: initialRect, currentPoint: currentPoint, movingBottomEdge: false, aspectRatio: aspectRatio)
            case .bottom:
                return resizedVerticalEdge(initialRect: initialRect, currentPoint: currentPoint, movingBottomEdge: true, aspectRatio: aspectRatio)
            }
        }

        return resizedFreeformRect(initialRect: initialRect, handle: handle, currentPoint: currentPoint)
    }

    private func resizedFreeformRect(initialRect: CGRect, handle: DragHandle, currentPoint: CGPoint) -> CGRect {
        let point = clampedPoint(currentPoint)
        var minX = initialRect.minX
        var maxX = initialRect.maxX
        var minY = initialRect.minY
        var maxY = initialRect.maxY

        switch handle {
        case .topLeft:
            minX = point.x
            maxY = point.y
        case .top:
            maxY = point.y
        case .topRight:
            maxX = point.x
            maxY = point.y
        case .right:
            maxX = point.x
        case .bottomRight:
            maxX = point.x
            minY = point.y
        case .bottom:
            minY = point.y
        case .bottomLeft:
            minX = point.x
            minY = point.y
        case .left:
            minX = point.x
        }

        var rect = CGRect(
            x: min(minX, maxX),
            y: min(minY, maxY),
            width: abs(maxX - minX),
            height: abs(maxY - minY)
        )

        if rect.width < minimumSelectionSize {
            rect.size.width = minimumSelectionSize
            if handle == .left || handle == .topLeft || handle == .bottomLeft {
                rect.origin.x = initialRect.maxX - minimumSelectionSize
            }
        }

        if rect.height < minimumSelectionSize {
            rect.size.height = minimumSelectionSize
            if handle == .bottom || handle == .bottomLeft || handle == .bottomRight {
                rect.origin.y = initialRect.maxY - minimumSelectionSize
            }
        }

        return clampedRect(rect)
    }

    private func resizedHorizontalEdge(
        initialRect: CGRect,
        currentPoint: CGPoint,
        movingLeftEdge: Bool,
        aspectRatio: CGFloat
    ) -> CGRect {
        let point = clampedPoint(currentPoint)
        let fixedX = movingLeftEdge ? initialRect.maxX : initialRect.minX
        let maxWidth = movingLeftEdge ? fixedX - bounds.minX : bounds.maxX - fixedX

        var width = min(max(abs(point.x - fixedX), minimumSelectionSize), maxWidth)
        var height = width / aspectRatio

        if height > bounds.height {
            height = bounds.height
            width = height * aspectRatio
        }

        let originX = movingLeftEdge ? fixedX - width : fixedX
        var originY = initialRect.midY - (height / 2)
        originY = min(max(originY, bounds.minY), bounds.maxY - height)

        return clampedRect(CGRect(x: originX, y: originY, width: width, height: height))
    }

    private func resizedVerticalEdge(
        initialRect: CGRect,
        currentPoint: CGPoint,
        movingBottomEdge: Bool,
        aspectRatio: CGFloat
    ) -> CGRect {
        let point = clampedPoint(currentPoint)
        let fixedY = movingBottomEdge ? initialRect.maxY : initialRect.minY
        let maxHeight = movingBottomEdge ? fixedY - bounds.minY : bounds.maxY - fixedY

        var height = min(max(abs(point.y - fixedY), minimumSelectionSize), maxHeight)
        var width = height * aspectRatio

        if width > bounds.width {
            width = bounds.width
            height = width / aspectRatio
        }

        let originY = movingBottomEdge ? fixedY - height : fixedY
        var originX = initialRect.midX - (width / 2)
        originX = min(max(originX, bounds.minX), bounds.maxX - width)

        return clampedRect(CGRect(x: originX, y: originY, width: width, height: height))
    }

    private func fittedRect(_ rect: CGRect, to aspectRatio: CGFloat) -> CGRect {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var width = max(rect.width, minimumSelectionSize)
        var height = max(rect.height, minimumSelectionSize)

        if width / max(height, 0.0001) > aspectRatio {
            height = width / aspectRatio
        } else {
            width = height * aspectRatio
        }

        let scale = min(min(bounds.width / width, bounds.height / height), 1)
        width *= scale
        height *= scale

        let fitted = CGRect(
            x: center.x - (width / 2),
            y: center.y - (height / 2),
            width: width,
            height: height
        )

        return clampedRect(fitted)
    }

    private func clampedRect(_ rect: CGRect) -> CGRect {
        let width = min(rect.width, bounds.width)
        let height = min(rect.height, bounds.height)
        let x = min(max(rect.minX, bounds.minX), bounds.maxX - width)
        let y = min(max(rect.minY, bounds.minY), bounds.maxY - height)
        return DisplayLocator.pixelAlignedRect(
            CGRect(x: x, y: y, width: width, height: height),
            scaleFactor: displayScaleFactor
        )
    }

    private func clampedPoint(_ point: CGPoint) -> CGPoint {
        let clamped = CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )

        return CGPoint(
            x: DisplayLocator.pixelAligned(clamped.x, scaleFactor: displayScaleFactor),
            y: DisplayLocator.pixelAligned(clamped.y, scaleFactor: displayScaleFactor)
        )
    }

    private func updateCursor(for point: CGPoint) {
        switch interaction {
        case .moving:
            NSCursor.closedHand.set()
        case .pendingResize:
            NSCursor.crosshair.set()
        case .resizing:
            NSCursor.crosshair.set()
        case .drawing:
            NSCursor.crosshair.set()
        case .pendingReplacement:
            NSCursor.crosshair.set()
        case .none:
            if let selectionRect, let handle = handle(at: point, in: selectionRect) {
                if handle.isHorizontalEdge {
                    NSCursor.resizeLeftRight.set()
                } else if handle.isVerticalEdge {
                    NSCursor.resizeUpDown.set()
                } else {
                    NSCursor.crosshair.set()
                }
            } else if let selectionRect, selectionRect.contains(point) {
                NSCursor.openHand.set()
            } else {
                NSCursor.crosshair.set()
            }
        }
    }

    private func isSelectionValid(_ rect: CGRect?) -> Bool {
        guard let rect else {
            return false
        }

        return rect.width >= minimumSelectionSize && rect.height >= minimumSelectionSize
    }
}
