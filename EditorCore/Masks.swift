import Foundation
import CoreImage

public struct NormalizedPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public enum MaskKind: String, Codable, Sendable { case brush, subject, linear, radial }
public enum BrushOperation: String, Codable, Sendable { case add, erase }

public struct BrushStroke: Codable, Equatable, Sendable {
    public var operation: BrushOperation
    public var points: [NormalizedPoint]
    public var size: Double
    public var feather: Double
    /// Absent in older projects: preserve their original separate-dab appearance.
    public var continuous: Bool?

    public init(operation: BrushOperation, points: [NormalizedPoint], size: Double, feather: Double, continuous: Bool = true) {
        self.operation = operation
        self.points = points
        self.size = size
        self.feather = feather
        self.continuous = continuous
    }
}

public struct EditMask: Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var kind: MaskKind
    public var enabled = true
    public var inverted = false
    public var center = NormalizedPoint(0.5, 0.5)
    public var radiusX = 0.3
    public var radiusY = 0.3
    public var rotationDegrees: Double?
    public var start = NormalizedPoint(0.5, 0.2)
    public var end = NormalizedPoint(0.5, 0.8)
    public var feather = 0.3
    public var strokes: [BrushStroke] = []
    public var mattePNG: Data?
    /// Nil is an ordinary/legacy mask. A value owns the photo Easy subject base;
    /// adjustment remains the persistent manual delta, including at zero.
    public var subjectEnhancement: Double?
    public var adjustment = AdjustmentVector()

    public var subjectBase: AdjustmentVector {
        guard kind == .subject, let amount = subjectEnhancement, amount.isFinite else { return AdjustmentVector() }
        let u = min(1, abs(amount)/100)
        let strength = u * (1.5 - 0.5*u)
        var base = AdjustmentVector()
        if amount < 0 {
            base[.exposure] = -0.65*strength; base[.contrast] = 14*strength
            base[.shadows] = 7*strength; base[.blacks] = -4*strength; base[.highlights] = -8*strength
        } else {
            base[.exposure] = 0.6*strength; base[.shadows] = 16*strength
            base[.contrast] = 6*strength; base[.highlights] = -18*strength; base[.whites] = -4*strength
        }
        return base
    }
    public var effectiveAdjustment: AdjustmentVector {
        subjectEnhancement == nil ? adjustment : subjectBase.adding(adjustment, clamp: true)
    }
    public mutating func setEffective(_ parameter: Parameter, to value: Double) {
        adjustment[parameter] = value - subjectBase[parameter]
    }

    public init(name: String, kind: MaskKind) { self.name = name; self.kind = kind }

    public func invertedCopy() -> EditMask {
        var copy = self
        copy.id = UUID()
        copy.name += " — Inverse"
        copy.inverted.toggle()
        copy.subjectEnhancement = nil
        copy.adjustment = AdjustmentVector()
        return copy
    }
}

public enum MaskMath {
    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func smooth(_ x: Double) -> Double { let t = clamp(x); return t * t * (3 - 2 * t) }

    public static func alpha(at point: NormalizedPoint, mask: EditMask) -> Double {
        var value = 0.0
        switch mask.kind {
        case .linear:
            let dx = mask.end.x - mask.start.x
            let dy = mask.end.y - mask.start.y
            let length = max(0.00001, dx * dx + dy * dy)
            let projection = ((point.x - mask.start.x) * dx + (point.y - mask.start.y) * dy) / length
            value = smooth((projection - 0.5) / max(0.01, mask.feather) + 0.5)
        case .radial:
            let angle = (mask.rotationDegrees ?? 0) * .pi / 180
            let x = point.x - mask.center.x
            let y = point.y - mask.center.y
            let dx = (x * cos(angle) + y * sin(angle)) / max(0.0001, mask.radiusX)
            let dy = (-x * sin(angle) + y * cos(angle)) / max(0.0001, mask.radiusY)
            let distance = sqrt(dx * dx + dy * dy)
            value = 1 - smooth((distance - (1 - mask.feather)) / max(0.01, mask.feather))
        case .brush, .subject:
            value = 0
        }
        for stroke in mask.strokes {
            let radius = max(0.0001, stroke.size / 2)
            var strokeAlpha = 0.0
            for sample in stroke.points {
                let distance = hypot(point.x - sample.x, point.y - sample.y)
                let weight = 1 - smooth((distance - radius * (1 - stroke.feather)) / max(0.0001, radius * stroke.feather))
                strokeAlpha = max(strokeAlpha, weight)
            }
            if stroke.operation == .add { value = max(value, strokeAlpha) }
            else { value *= 1 - strokeAlpha }
        }
        return mask.inverted ? 1 - value : value
    }
}

private final class BrushKernelAnchor {}

public enum MaskRenderer {
    // Reconstructing ImageIO's PNG decoder per render costs ~150 ms for a 12 MP
    // matte. Reuse the immutable source graph, bounded by count and estimated size.
    private static let matteCache: NSCache<NSData, CIImage> = {
        let cache = NSCache<NSData, CIImage>()
        cache.countLimit = 4
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()
    private static func matteImage(_ data: Data) -> CIImage? {
        let key = data as NSData
        if let image = matteCache.object(forKey: key) { return image }
        guard let image = CIImage(data: data) else { return nil }
        matteCache.setObject(image, forKey: key, cost: data.count + Int(image.extent.width * image.extent.height * 4))
        return image
    }
    private static let pathKernel: CIKernel = {
        let url = Bundle(for: BrushKernelAnchor.self).url(forResource: "default", withExtension: "metallib")!
        return try! CIKernel(functionName: "continuousBrush", fromMetalLibraryData: Data(contentsOf: url))
    }()

    private static func pathImage(_ stroke: BrushStroke, extent: CGRect, radius: Double) -> CIImage {
        var result = solid(0, extent: extent)
        // Fixed-size kernels avoid recompiling a growing per-dab expression during a drag.
        for start in stride(from: 0, to: stroke.points.count, by: 15) {
            let points = Array(stroke.points[start..<min(start + 16, stroke.points.count)])
            var packed: [CIVector] = []
            for index in stride(from: 0, to: 16, by: 2) {
                let a = points[min(index, points.count - 1)]
                let b = points[min(index + 1, points.count - 1)]
                packed.append(CIVector(x: extent.minX + a.x * extent.width, y: extent.minY + a.y * extent.height,
                                       z: extent.minX + b.x * extent.width, w: extent.minY + b.y * extent.height))
            }
            let xs = points.map { extent.minX + $0.x * extent.width }
            let ys = points.map { extent.minY + $0.y * extent.height }
            let bounds = CGRect(x: xs.min()! - radius - 1, y: ys.min()! - radius - 1,
                                width: xs.max()! - xs.min()! + 2 * radius + 2, height: ys.max()! - ys.min()! + 2 * radius + 2).intersection(extent)
            let args: [Any] = packed + [CIVector(x: radius, y: stroke.feather, z: Double(points.count), w: 0)]
            let chunk = pathKernel.apply(extent: bounds, roiCallback: { _, rect in rect }, arguments: args)!
            result = chunk.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: result]).cropped(to: extent)
        }
        return result
    }
    private static func solid(_ value: CGFloat, extent: CGRect) -> CIImage {
        CIImage(color: CIColor(red: value, green: value, blue: value, alpha: 1)).cropped(to: extent)
    }

    public static func alphaImage(for mask: EditMask, extent: CGRect) -> CIImage {
        var alpha: CIImage
        switch mask.kind {
        case .linear:
            let dx = (mask.end.x - mask.start.x) * extent.width
            let dy = (mask.end.y - mask.start.y) * extent.height
            let midX = extent.minX + (mask.start.x + mask.end.x) * extent.width / 2
            let midY = extent.minY + (mask.start.y + mask.end.y) * extent.height / 2
            let scale = max(mask.feather, 0.01) / 2
            alpha = CIImage.empty().applyingFilter("CILinearGradient", parameters: [
                "inputPoint0": CIVector(x: midX - dx * scale, y: midY - dy * scale),
                "inputPoint1": CIVector(x: midX + dx * scale, y: midY + dy * scale),
                "inputColor0": CIColor.black,
                "inputColor1": CIColor.white
            ]).cropped(to: extent)
        case .radial:
            let radius = min(extent.width, extent.height)
            let center = CIVector(x: extent.minX + mask.center.x * extent.width, y: extent.minY + mask.center.y * extent.height)
            let circle = CIImage.empty().applyingFilter("CIRadialGradient", parameters: [
                "inputCenter": center,
                "inputRadius0": radius * (1 - mask.feather),
                "inputRadius1": radius,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])
            let transform = CGAffineTransform(translationX: -center.x, y: -center.y)
                .concatenating(CGAffineTransform(scaleX: mask.radiusX * extent.width / radius, y: mask.radiusY * extent.height / radius))
                .concatenating(CGAffineTransform(rotationAngle: (mask.rotationDegrees ?? 0) * .pi / 180))
                .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
            alpha = circle.transformed(by: transform).cropped(to: extent)
        case .subject:
            if let data = mask.mattePNG, let matte = matteImage(data), matte.extent.width > 0, matte.extent.height > 0 {
                alpha = matte.transformed(by: CGAffineTransform(scaleX: extent.width / matte.extent.width, y: extent.height / matte.extent.height))
                    .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY)).cropped(to: extent)
            } else { alpha = solid(0, extent: extent) }
        case .brush:
            alpha = solid(0, extent: extent)
        }
        for stroke in mask.strokes {
            let radius = max(1, stroke.size * min(extent.width, extent.height) / 2)
            if stroke.continuous == true, !stroke.points.isEmpty {
                let brush = pathImage(stroke, extent: extent, radius: radius)
                alpha = stroke.operation == .add
                    ? brush.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: alpha])
                    : brush.applyingFilter("CIColorInvert").applyingFilter("CIMinimumCompositing", parameters: [kCIInputBackgroundImageKey: alpha])
                continue
            }
            for point in stroke.points {
                let center = CIVector(x: extent.minX + point.x * extent.width, y: extent.minY + point.y * extent.height)
                let brush = CIImage.empty().applyingFilter("CIRadialGradient", parameters: [
                    "inputCenter": center,
                    "inputRadius0": radius * (1 - stroke.feather),
                    "inputRadius1": radius,
                    "inputColor0": CIColor.white,
                    "inputColor1": CIColor.black
                ]).cropped(to: extent)
                alpha = stroke.operation == .add
                    ? brush.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: alpha])
                    : brush.applyingFilter("CIColorInvert").applyingFilter("CIMinimumCompositing", parameters: [kCIInputBackgroundImageKey: alpha])
            }
        }
        return mask.inverted ? alpha.applyingFilter("CIColorInvert") : alpha
    }
}

public extension CoreRenderer {
    static func render(_ source: CIImage, color: ColorState, masks: [EditMask]) -> CIImage {
        var current = render(source, adjustment: color.effective)
        for mask in masks where mask.enabled && !mask.effectiveAdjustment.isNeutral {
            let local = render(current, adjustment: mask.effectiveAdjustment)
            let alpha = MaskRenderer.alphaImage(for: mask, extent: source.extent)
            current = local.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: current,
                "inputMaskImage": alpha
            ])
        }
        return current
    }
}
