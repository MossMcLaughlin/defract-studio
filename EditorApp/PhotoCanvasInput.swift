import SwiftUI
import AppKit
import EditorCore

/// Native pointer intake is independent of asynchronous preview materialization.
/// A window-local monitor keeps the final mouse-up even outside the canvas.
struct PhotoCanvasInput: NSViewRepresentable {
    let model: EditorModel
    let projection: CanvasProjection
    let masks: Bool
    let onPan: (CGSize) -> Void
    let onScroll: (CGFloat, CGPoint) -> Void

    func makeNSView(context: Context) -> PointerView { PointerView() }
    func updateNSView(_ view: PointerView, context: Context) {
        view.configure(model: model, projection: projection, masks: masks, onPan: onPan, onScroll: onScroll)
    }
    static func dismantleNSView(_ view: PointerView, coordinator: ()) { view.detach() }

    final class PointerView: NSView {
        weak var model: EditorModel?
        var projection: CanvasProjection?
        var masks = false
        var onPan: ((CGSize) -> Void)?
        var onScroll: ((CGFloat, CGPoint) -> Void)?
        private var monitor: Any?
        private var resignObserver: NSObjectProtocol?
        private var context = ""
        private var space = false
        private var draggingHand = false
        private var last: CGPoint?
        private var lastAccepted: NormalizedPoint?
        private var dragOrigin = CGPoint.zero
        private var originalPan = CGSize.zero
        private var frozen: CanvasProjection?
        private var feedback = NSBezierPath()
        private var pending: [(Int, NSBezierPath)] = []
        private var hover: CGPoint?
        private var tracking: NSTrackingArea?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func configure(model: EditorModel, projection: CanvasProjection, masks: Bool,
                       onPan: @escaping (CGSize) -> Void, onScroll: @escaping (CGFloat, CGPoint) -> Void) {
            let key = contextKey(model, masks: masks)
            if key != context || (frozen != nil && self.projection != projection && !draggingHand) {
                finish()
                pending.removeAll()
                releaseTemporaryHand()
            }
            if self.projection != projection && frozen == nil { pending.removeAll() }
            if !feedback.isEmpty && !model.strokeIsActive {
                feedback = NSBezierPath(); frozen = nil; last = nil; lastAccepted = nil
                pending.removeAll()
            }
            context = key; self.model = model; self.projection = projection; self.masks = masks
            self.onPan = onPan; self.onScroll = onScroll
            pending.removeAll { $0.0 <= model.deliveredPhotoRevision }
            if hover != nil { updateCursor() }
            needsDisplay = true
        }
        private func contextKey(_ model: EditorModel, masks: Bool) -> String {
            "\(model.workspaceRevision):\(model.selectedID?.uuidString ?? ""):\(model.draft?.sourcePath ?? ""):\(model.selectedMaskID?.uuidString ?? ""):\(model.maskTool):\(masks):\(model.cropEditing)"
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.leftMouseDragged,.leftMouseUp,.mouseMoved,.scrollWheel,.keyDown,.keyUp]) { [weak self] event in
                self?.handle(event) ?? event
            }
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.finish(); self?.space = false; self?.model?.temporaryHand = false; self?.hover = nil; self?.needsDisplay = true; NSCursor.arrow.set() }
            }
        }
        func detach() {
            finish()
            if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }; resignObserver = nil
            releaseTemporaryHand()
            NSCursor.arrow.set()
        }
        private func releaseTemporaryHand() {
            // A representable can be removed during a SwiftUI graph update.
            if space, let model, model.temporaryHand { model.temporaryHand = false }
            space = false
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect], owner: self)
            addTrackingArea(area); tracking = area
        }
        override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true; if frozen == nil { NSCursor.arrow.set() } }
        private var brush: Bool {
            guard let model else { return false }
            return masks && model.maskTool == .edit && (model.selectedMask?.kind == .brush || model.selectedMask?.kind == .subject)
        }
        private var hand: Bool { space || !masks || model?.selectedMask == nil || model?.maskTool == .hand }
        private func updateCursor() {
            guard hover != nil else { NSCursor.arrow.set(); return }
            if hand { (draggingHand ? NSCursor.closedHand : NSCursor.openHand).set() }
            else if brush { NSCursor.crosshair.set() }
            else { NSCursor.arrow.set() }
        }
        private func handle(_ event: NSEvent) -> NSEvent? {
            guard event.window === window, let model, projection != nil, !model.cropEditing else { return event }
            let isKey = event.type == .keyDown || event.type == .keyUp
            let point = convert(isKey ? (window?.mouseLocationOutsideOfEventStream ?? event.locationInWindow) : event.locationInWindow, from: nil)
            let inside = bounds.contains(point)
            if event.type == .keyDown || event.type == .keyUp {
                guard event.keyCode == 49 else { return event }
                return spaceKey(down: event.type == .keyDown, at: point,
                                textEditing: window?.firstResponder is NSTextView,
                                command: event.modifierFlags.contains(.command)) ? nil : event
            }

            if event.type == .scrollWheel, inside {
                finish(); onScroll?(event.scrollingDeltaY, point); return nil
            }
            if event.type == .mouseMoved, inside { hover = point; updateCursor(); needsDisplay = true; return event }
            if event.type == .leftMouseDown, inside, hand || brush {
                window?.makeFirstResponder(nil)
                beginPointer(at:point, pan:hand)
                return nil
            }
            if event.type == .leftMouseDragged || event.type == .leftMouseUp, frozen != nil {
                continuePointer(to:point, ending:event.type == .leftMouseUp)
                return nil
            }
            return event
        }
        /// Key-up belongs to us once Space was accepted, even if focus/modifiers
        /// changed during the pan. Unowned Space must retain normal text behavior.
        @discardableResult func spaceKey(down: Bool, at point: CGPoint, textEditing: Bool, command: Bool) -> Bool {
            if down {
                guard !command, !textEditing, bounds.contains(point) || frozen != nil || space else { return false }
                if !space { finish(); model?.finishCanvasGesture(); space = true; model?.temporaryHand = true }
            } else {
                guard space else { return false }
                finish(); space = false; model?.temporaryHand = false
            }
            hover = bounds.contains(point) ? point : nil
            updateCursor(); needsDisplay = true
            return true
        }
        var hasImmediateFeedback: Bool { !feedback.isEmpty }
        func beginPointer(at point: CGPoint, pan: Bool) {
            guard let projection, let model, context == contextKey(model, masks: masks) else { return }
            finish(); frozen = projection; last = point; dragOrigin = point; originalPan = projection.pan
            draggingHand = pan; hover = point
            if !pan { appendSegment(point,point,final:false) }
            updateCursor(); needsDisplay = true
        }
        func continuePointer(to point: CGPoint, ending: Bool) {
            guard let previous = last, frozen != nil else { return }
            hover = bounds.contains(point) ? point : nil
            if draggingHand {
                onPan?(CGSize(width:originalPan.width+point.x-dragOrigin.x,height:originalPan.height+point.y-dragOrigin.y))
            } else { appendSegment(previous,point,final:ending) }
            last = point
            if ending { finish() }
            updateCursor(); needsDisplay = true
        }
        private func appendSegment(_ a: CGPoint, _ b: CGPoint, final: Bool) {
            guard let frozen, let model, let (start,end) = frozen.clippedSegment(from:a,to:b) else { lastAccepted = nil; return }
            if lastAccepted == nil {
                if feedback.isEmpty { guard model.beginStroke(at:start) else { return } }
                else { model.extendStroke(to:start, disconnected:true) }
                feedback.move(to:frozen.viewPoint(start))
            } else if lastAccepted != start {
                model.extendStroke(to:start, disconnected:true)
                feedback.move(to:frozen.viewPoint(start))
            }
            model.extendStroke(to:end, final:final)
            // A click is rendered as a round cap, without waiting for a CI render.
            if start == end { feedback.line(to:CGPoint(x:frozen.viewPoint(end).x+0.01,y:frozen.viewPoint(end).y)) }
            else { feedback.line(to:frozen.viewPoint(end)) }
            lastAccepted = end
        }
        private func finish() {
            if !feedback.isEmpty, let model {
                model.endStroke()
                if let path = feedback.copy() as? NSBezierPath { pending.append((model.previewRevision,path)) }
                if pending.count > 8 { pending.removeFirst(pending.count-8) }
            }
            feedback = NSBezierPath(); frozen = nil; last = nil; lastAccepted = nil; draggingHand = false
            needsDisplay = true
        }
        private var diameter: CGFloat {
            guard let model, let p = frozen ?? projection else { return 8 }
            let center = NormalizedPoint(0.5,0.5)
            let edge = NormalizedPoint(0.5 + model.brushSize*min(p.sourceSize.width,p.sourceSize.height)/max(1,2*p.sourceSize.width),0.5)
            let a=p.viewPoint(center), b=p.viewPoint(edge)
            return max(2,2*hypot(a.x-b.x,a.y-b.y))
        }
        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard let p = projection else { return }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect:p.paintRect).addClip()
            NSColor.systemPink.withAlphaComponent(0.35).setStroke()
            for path in pending.map({$0.1}) + [feedback] {
                path.lineWidth = diameter; path.lineCapStyle = .round; path.lineJoinStyle = .round; path.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
            if brush && !space, let hover {
                NSColor.white.setStroke()
                let ring=NSBezierPath(ovalIn:CGRect(x:hover.x-diameter/2,y:hover.y-diameter/2,width:diameter,height:diameter))
                ring.lineWidth=1; ring.stroke()
            }
        }
    }
}
