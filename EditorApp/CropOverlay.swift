import SwiftUI
import EditorCore

struct CropOverlay: View {
    static let canvasInset: CGFloat = 8
    @ObservedObject var model: EditorModel
    var zoom: Double = 1
    var pan: CGSize = .zero
    @State private var dragStart: CropDrag?
    private let handles: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 0.5),
        CGPoint(x: 1, y: 1), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0.5)
    ]
    private let gold = Color(red: 199 / 255, green: 166 / 255, blue: 106 / 255)

    var body: some View {
        GeometryReader { view in
            if let recipe = model.draft, model.sourceSize.width > 0, model.sourceSize.height > 0 {
                let source = model.sourceSize
                let inset = Self.canvasInset
                let innerSize = CGSize(width: max(1, view.size.width - 2 * inset),
                                       height: max(1, view.size.height - 2 * inset))
                let projection = CanvasProjection(sourceSize: source, geometry: Geometry(), frame: nil,
                                                  viewSize: innerSize, zoom: zoom, pan: pan)
                let scale = projection.imageRect.width / source.width
                let crop = recipe.geometry.cropRect(in: CGRect(origin: .zero, size: source))
                let frame = CGRect(x: inset + projection.imageRect.minX + crop.minX * scale,
                                   y: inset + projection.imageRect.minY + (source.height - crop.maxY) * scale,
                                   width: crop.width * scale, height: crop.height * scale)

                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: view.size))
                        path.addRect(frame)
                    }
                    .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                    Rectangle().stroke(gold, lineWidth: 2)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle())
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .gesture(drag(handle: nil, scale: scale))
                    ForEach(handles.indices, id: \.self) { index in
                        let handle = handles[index]
                        Circle().fill(gold)
                            .frame(width: 10, height: 10)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                            .position(x: frame.minX + frame.width * handle.x,
                                      y: frame.minY + frame.height * handle.y)
                            .gesture(drag(handle: handle, scale: scale))
                    }
                }
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .accessibilityLabel("Crop frame. Drag inside to move or drag handles to resize.")
    }

    private func drag(handle: CGPoint?, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { update($0.translation, handle: handle, scale: scale) }
            .onEnded { value in
                update(value.translation, handle: handle, scale: scale)
                if dragStart != nil { model.endGesture() }
                dragStart = nil
            }
    }

    private func update(_ translation: CGSize, handle: CGPoint?, scale: CGFloat) {
        if dragStart == nil, let geometry = model.draft?.geometry, scale > 0 {
            dragStart = CropDrag(geometry: geometry, sourceSize: model.sourceSize, scale: scale, handle: handle)
            model.beginGesture()
        }
        if let changed = dragStart?.geometry(after: translation), changed != model.draft?.geometry {
            model.change { $0.geometry = changed }
        }
    }
}

/// Projects a drag into the uncropped source. The opposite edge or corner stays anchored while resizing.
struct CropDrag {
    let geometry: Geometry
    let sourceSize: CGSize
    let scale: CGFloat
    let handle: CGPoint?

    func geometry(after translation: CGSize) -> Geometry {
        guard scale > 0, translation != .zero else { return geometry }
        let bounds = CGRect(origin: .zero, size: sourceSize)
        let crop = geometry.cropRect(in: bounds)
        let dx = translation.width / scale
        let dy = -translation.height / scale
        var result = geometry
        var rect = crop

        if let handle {
            let x = handle.x
            let y = 1 - handle.y    // The source uses bottom-left coordinates.
            if geometry.aspect.ratio != nil {
                var largest = geometry
                largest.cropScale = 1
                let size = largest.cropRect(in: bounds).size
                let anchorX = crop.minX + (1 - x) * crop.width
                let anchorY = crop.minY + (1 - y) * crop.height
                let direction = CGPoint(x: (2 * x - 1) * size.width, y: (2 * y - 1) * size.height)
                let delta = (dx * direction.x + dy * direction.y) / (direction.x * direction.x + direction.y * direction.y)
                let limit = min(1, maxLength(anchor: anchorX, at: 1 - x, limit: sourceSize.width) / size.width,
                                maxLength(anchor: anchorY, at: 1 - y, limit: sourceSize.height) / size.height)
                result.cropScale = min(max(0.1, limit), max(0.1, geometry.cropScale + delta))
                rect.size = CGSize(width: size.width * result.cropScale, height: size.height * result.cropScale)
                rect.origin = CGPoint(x: anchorX - (1 - x) * rect.width, y: anchorY - (1 - y) * rect.height)
            } else {
                let horizontal = resize(origin: crop.minX, length: crop.width, edge: x, delta: dx, limit: sourceSize.width)
                let vertical = resize(origin: crop.minY, length: crop.height, edge: y, delta: dy, limit: sourceSize.height)
                rect = CGRect(x: horizontal.origin, y: vertical.origin, width: horizontal.length, height: vertical.length)
                if rect == crop { return geometry }
                result.aspect = .free
                result.freeWidth = rect.width / sourceSize.width
                result.freeHeight = rect.height / sourceSize.height
            }
        } else {
            if geometry.aspect == .original { return geometry }
            rect = crop.offsetBy(dx: dx, dy: dy)
        }
        let travelX = max(0, sourceSize.width - rect.width)
        let travelY = max(0, sourceSize.height - rect.height)
        if travelX > 0 { result.centerX = min(1, max(0, rect.minX / travelX)) }
        if travelY > 0 { result.centerY = min(1, max(0, rect.minY / travelY)) }
        return result
    }

    private func maxLength(anchor: CGFloat, at fraction: CGFloat, limit: CGFloat) -> CGFloat {
        let before = fraction > 0 ? anchor / fraction : limit
        let after = fraction < 1 ? (limit - anchor) / (1 - fraction) : limit
        return min(before, after)
    }

    private func resize(origin: CGFloat, length: CGFloat, edge: CGFloat, delta: CGFloat,
                        limit: CGFloat) -> (origin: CGFloat, length: CGFloat) {
        let minimum = limit * 0.1
        if edge == 0 {
            let end = origin + length
            let start = min(max(0, end - minimum), max(0, origin + delta))
            return (start, end - start)
        }
        if edge == 1 { return (origin, min(limit - origin, max(minimum, length + delta))) }
        return (origin, length)
    }
}
