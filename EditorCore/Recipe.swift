import Foundation

public enum Parameter: String, CaseIterable, Codable, Hashable, Sendable {
    case exposure, contrast, highlights, shadows, whites, blacks
    case temperature, tint, saturation, vibrance
    case redHue, redSaturation, redLuminance
    case orangeHue, orangeSaturation, orangeLuminance
    case yellowHue, yellowSaturation, yellowLuminance
    case greenHue, greenSaturation, greenLuminance
    case aquaHue, aquaSaturation, aquaLuminance
    case blueHue, blueSaturation, blueLuminance
    case purpleHue, purpleSaturation, purpleLuminance
    case magentaHue, magentaSaturation, magentaLuminance
    case clarity, dehaze

    public var limits: ClosedRange<Double> {
        self == .exposure ? -3...3 : self == .dehaze ? 0...100 : -100...100
    }
    public var title: String {
        rawValue.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized
    }
}

public struct AdjustmentVector: Codable, Equatable, Sendable {
    private var values: [Parameter: Double] = [:]

    public init() {}

    public subscript(_ parameter: Parameter) -> Double {
        get { values[parameter] ?? 0 }
        set { values[parameter] = newValue }
    }

    public var isNeutral: Bool { Parameter.allCases.allSatisfy { self[$0] == 0 } }

    public func adding(_ other: AdjustmentVector, clamp: Bool = false) -> AdjustmentVector {
        var result = AdjustmentVector()
        for parameter in Parameter.allCases {
            let value = self[parameter] + other[parameter]
            result[parameter] = clamp ? min(parameter.limits.upperBound, max(parameter.limits.lowerBound, value)) : value
        }
        return result
    }
}

public struct EasySettings: Codable, Equatable, Sendable {
    public var waterColor = 0.0
    public var colorRecovery = 0.0
    public var light = 0.0
    public var visibility = 0.0
    public init() {}
}

public struct ColorState: Codable, Equatable, Sendable {
    public private(set) var easy = EasySettings()
    public private(set) var base = AdjustmentVector()
    public private(set) var manualDelta = AdjustmentVector()
    public private(set) var effective = AdjustmentVector()
    public var underwaterMappingVersion = 1
    public private(set) var waterColorContribution: AdjustmentVector?

    public init(mappingVersion: Int = 1) { underwaterMappingVersion = mappingVersion }

    public mutating func setEasy(_ update: (inout EasySettings) -> Void, observations: SourceObservations? = nil) {
        let previousWater = easy.waterColor
        update(&easy)
        if underwaterMappingVersion == 3 {
            if waterColorContribution == nil || easy.waterColor != previousWater {
                waterColorContribution = WaterColorCalibration.evaluate(easy.waterColor, observations: observations)
            }
            var other = easy
            other.waterColor = 0
            base = EasyMapping.evaluate(other, version: 2).adding(waterColorContribution ?? AdjustmentVector())
        } else { base = EasyMapping.evaluate(easy, version: underwaterMappingVersion) }
        effective = base.adding(manualDelta, clamp: true)
    }

    public mutating func setEffective(_ parameter: Parameter, to value: Double) {
        manualDelta[parameter] = min(parameter.limits.upperBound, max(parameter.limits.lowerBound, value)) - base[parameter]
        effective = base.adding(manualDelta, clamp: true)
    }

    public mutating func resetManual() {
        manualDelta = AdjustmentVector()
        effective = base
    }

    public mutating func resetManual(_ parameters: [Parameter]) {
        for parameter in parameters { manualDelta[parameter] = 0 }
        effective = base.adding(manualDelta, clamp: true)
    }

    public mutating func resetEasy() {
        easy = EasySettings()
        base = AdjustmentVector()
        effective = base.adding(manualDelta, clamp: true)
        waterColorContribution = nil
    }
}

/// Mapping 3 uses only ordinary mixer parameters. No media IO or per-frame evaluation.
public enum WaterColorCalibration {
    public static func evaluate(_ coordinate: Double, observations: SourceObservations?) -> AdjustmentVector {
        guard coordinate.isFinite, coordinate != 0 else { return AdjustmentVector() }
        let u = min(1, abs(coordinate) / 100)
        let amount = u * u * (3 - 2 * u)
        var steering = 0.0, blue = 0.0, aqua = 0.0, green = 0.0
        if observations?.source?.dynamicRange != .hlg, observations?.source?.dynamicRange != .pq,
           let water = observations?.scene?.water,
           [water.confidence, water.blue, water.aqua, water.green].allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) {
            let total = water.blue + water.aqua + water.green
            if total > 0 {
                blue = water.blue / total; aqua = water.aqua / total; green = water.green / total
                let confidence = water.confidence
                steering = confidence * confidence * (3 - 2 * confidence)
            }
        }
        var result = AdjustmentVector()
        if coordinate > 0 {
            // Full-scale generic shaping is mild; trusted aqua/green steers hue more than blue.
            result[.greenHue] = amount * 30 * steering * (green + 0.4 * aqua)
            result[.aquaHue] = amount * (16 + 24 * steering * (aqua + 0.6 * green) - 8 * steering * blue)
            result[.greenSaturation] = -amount * 8 * steering * green
            result[.aquaSaturation] = -amount * (3 + 5 * steering * aqua)
            result[.blueSaturation] = amount * (-2 + 4 * steering * blue)
            result[.aquaLuminance] = amount * (2 + 4 * steering * aqua)
            result[.blueLuminance] = amount
        } else {
            // Softening has no hue rotation: negative Water Color cannot reverse blue into green.
            result[.aquaSaturation] = -amount * (8 + 4 * steering * aqua)
            result[.blueSaturation] = -amount * (10 + 4 * steering * blue)
            result[.aquaLuminance] = 2 * amount
            result[.blueLuminance] = 3 * amount
        }
        return result
    }
}

public enum EasyMapping {
    private typealias Knot = (Double, [Parameter: Double])

    private static let water: [Knot] = [
        (-100, [.aquaHue: 12, .aquaSaturation: -10, .blueSaturation: 5, .blueLuminance: -5]),
        (-50, [.aquaHue: 6, .aquaSaturation: -5, .blueSaturation: 2, .blueLuminance: -2]),
        (0, [:]),
        (50, [.temperature: 7, .tint: 7, .greenHue: 25, .aquaHue: 15, .greenSaturation: -10, .aquaSaturation: 2, .blueSaturation: 4, .blueLuminance: 1, .whites: 2]),
        (100, [.temperature: 14, .tint: 14, .greenHue: 50, .aquaHue: 30, .greenSaturation: -22, .aquaSaturation: 4, .blueSaturation: 8, .blueLuminance: 2, .whites: 4])
    ]
    private static let recovery: [Knot] = [
        (0, [:]),
        (50, [.saturation: 5, .vibrance: 8, .redSaturation: 7, .orangeSaturation: 9, .yellowSaturation: 3, .redLuminance: -2, .orangeLuminance: 2, .yellowLuminance: 2, .greenLuminance: 1, .aquaLuminance: 1, .blueLuminance: -2, .shadows: 2]),
        (100, [.saturation: 10, .vibrance: 16, .redSaturation: 14, .orangeSaturation: 18, .yellowSaturation: 6, .redLuminance: -4, .orangeLuminance: 4, .yellowLuminance: 4, .greenLuminance: 2, .aquaLuminance: 2, .blueLuminance: -4, .shadows: 4])
    ]
    private static let light: [Knot] = [
        (-100, [.exposure: -0.8, .contrast: 5, .highlights: -8, .shadows: -20, .blacks: -10]),
        (-50, [.exposure: -0.35, .contrast: 2, .highlights: -4, .shadows: -8, .blacks: -4]),
        (0, [:]),
        (50, [.exposure: 0.35, .contrast: 2, .highlights: -5, .shadows: 9, .whites: 1]),
        (100, [.exposure: 0.8, .contrast: 4, .highlights: -12, .shadows: 18, .whites: 2])
    ]
    private static let visibilityV1: [Knot] = [
        (0, [:]), (50, [.contrast: 6, .blacks: -4, .highlights: -2]),
        (100, [.contrast: 12, .blacks: -8, .highlights: -4])
    ]
    private static let visibilityV2: [Knot] = [
        (0, [:]), (50, [.contrast: 4, .blacks: -3, .highlights: -2, .clarity: 8, .dehaze: 10]),
        (100, [.contrast: 8, .blacks: -5, .highlights: -4, .clarity: 16, .dehaze: 20])
    ]

    private static func interpolate(_ value: Double, knots: [Knot]) -> AdjustmentVector {
        let bounded = min(knots.last!.0, max(knots.first!.0, value))
        let upper = knots.firstIndex { $0.0 >= bounded } ?? knots.count - 1
        let lower = max(0, upper - 1)
        let span = knots[upper].0 - knots[lower].0
        let fraction = span == 0 ? 0 : (bounded - knots[lower].0) / span
        var vector = AdjustmentVector()
        for parameter in Parameter.allCases {
            let a = knots[lower].1[parameter] ?? 0
            let b = knots[upper].1[parameter] ?? 0
            vector[parameter] = a + (b - a) * fraction
        }
        return vector
    }

    public static func evaluate(_ easy: EasySettings, version: Int = 1, observations: SourceObservations? = nil) -> AdjustmentVector {
        let waterValue = version == 3 ? WaterColorCalibration.evaluate(easy.waterColor, observations: observations)
            : interpolate(easy.waterColor, knots: water)
        return waterValue
            .adding(interpolate(easy.colorRecovery, knots: recovery))
            .adding(interpolate(easy.light, knots: light))
            .adding(interpolate(easy.visibility, knots: version >= 2 ? visibilityV2 : visibilityV1))
    }
}

public enum MediaKind: String, Codable, Sendable { case photo, video }

/// Tagged evidence only. Dimensions are encoded pixels, before display orientation.
public struct SourceMetadata: Codable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable { case imageIO, coreMediaFormatDescription }
    public var origin: Origin
    public var format: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var cameraMake: String?
    public var cameraModel: String?
    public var iso: Double?
    public var exposureSeconds: Double?
    public var flashFired: Bool?

    public init(origin: Origin, format: String? = nil, pixelWidth: Int? = nil, pixelHeight: Int? = nil,
                cameraMake: String? = nil, cameraModel: String? = nil, iso: Double? = nil,
                exposureSeconds: Double? = nil, flashFired: Bool? = nil) {
        self.origin = origin; self.format = format
        self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
        self.cameraMake = cameraMake; self.cameraModel = cameraModel
        self.iso = iso; self.exposureSeconds = exposureSeconds; self.flashFired = flashFired
    }
}

public struct SourceColorDescriptor: Codable, Equatable, Sendable {
    public enum DynamicRange: String, Codable, Sendable { case sdr, hlg, pq, unknown }
    public var sourceBitDepth: Int?
    public var primaries: String?
    public var transfer: String?
    public var matrix: String?
    public var fullRange: Bool?
    public var profile: String?
    public var dynamicRange: DynamicRange
    public var orientation: Int?
    public var evidence: String
    public var metadata: SourceMetadata?

    public init(sourceBitDepth: Int? = nil, primaries: String? = nil, transfer: String? = nil,
                matrix: String? = nil, fullRange: Bool? = nil, profile: String? = nil,
                dynamicRange: DynamicRange = .unknown, orientation: Int? = nil, evidence: String,
                metadata: SourceMetadata? = nil) {
        self.sourceBitDepth = sourceBitDepth
        self.primaries = primaries
        self.transfer = transfer
        self.matrix = matrix
        self.fullRange = fullRange
        self.profile = profile
        self.dynamicRange = dynamicRange
        self.orientation = orientation
        self.evidence = evidence
        self.metadata = metadata
    }

    /// Capture tags do not change the pixel interpretation used by existing estimators.
    public var analysisInterpretation: SourceColorDescriptor {
        var result = self
        result.metadata = nil
        return result
    }
}

public struct VideoTrim: Codable, Equatable, Sendable {
    public var startSeconds = 0.0
    public var endSeconds: Double?
    public init() {}
}

public enum VideoCodec: String, Codable, Sendable { case h264, hevc }

public struct TechnicalDetail: Codable, Equatable, Sendable {
    public var version = 1
    public var autoProtection = true
    public var colorNoise = 0.0
    public var luminanceNoise = 0.0
    public var sharpening = 0.0
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case version, autoProtection, colorNoise, luminanceNoise, sharpening
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
        autoProtection = try values.decodeIfPresent(Bool.self, forKey: .autoProtection) ?? true
        colorNoise = try values.decodeIfPresent(Double.self, forKey: .colorNoise) ?? 0
        luminanceNoise = try values.decodeIfPresent(Double.self, forKey: .luminanceNoise) ?? 0
        sharpening = try values.decodeIfPresent(Double.self, forKey: .sharpening) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(autoProtection, forKey: .autoProtection)
        try values.encode(colorNoise, forKey: .colorNoise)
        try values.encode(luminanceNoise, forKey: .luminanceNoise)
        try values.encode(sharpening, forKey: .sharpening)
    }
}

public struct NoiseAnalysisIdentity: Codable, Equatable, Sendable {
    public var version = 1
    public var sourcePath: String
    public var fileSize: Int64
    public var modificationTime: TimeInterval
    public var sourceColor: SourceColorDescriptor?
    public var trim: VideoTrim?

    public init(recipe: EditRecipe, fileSize: Int64, modificationTime: TimeInterval) {
        version = (recipe.rendererVersion ?? 1) >= 5 ? 2 : 1
        sourcePath = recipe.sourcePath
        self.fileSize = fileSize
        self.modificationTime = modificationTime
        sourceColor = recipe.sourceColor?.analysisInterpretation
        trim = recipe.kind == .video ? recipe.videoTrim : nil
    }

    public func matches(_ recipe: EditRecipe) -> Bool {
        version == ((recipe.rendererVersion ?? 1) >= 5 ? 2 : 1) && sourcePath == recipe.sourcePath
            && sourceColor?.analysisInterpretation == recipe.sourceColor?.analysisInterpretation
            && trim == (recipe.kind == .video ? recipe.videoTrim : nil)
    }
}

public struct NoiseAnalysis: Codable, Equatable, Sendable {
    public var identity: NoiseAnalysisIdentity
    public var chromaSigma: Double
    public var luminanceSigma: Double
    public var confidence: Double
    public var validTiles: Int
    public var frameCount: Int
    public var water: WaterAnalysis?
    /// Precision of the analysis CGImage when observed, never inferred source precision.
    public var analysisBitmapBitsPerComponent: Int?
    public var scene: SceneAnalysis?

    public init(identity: NoiseAnalysisIdentity, chromaSigma: Double, luminanceSigma: Double,
                confidence: Double, validTiles: Int, frameCount: Int, water: WaterAnalysis? = nil,
                analysisBitmapBitsPerComponent: Int? = nil) {
        self.identity = identity
        self.chromaSigma = chromaSigma
        self.luminanceSigma = luminanceSigma
        self.confidence = confidence
        self.validTiles = validTiles
        self.frameCount = frameCount
        self.water = water
        self.analysisBitmapBitsPerComponent = analysisBitmapBitsPerComponent
    }

    private enum CodingKeys: String, CodingKey {
        case identity, chromaSigma, luminanceSigma, confidence, validTiles, frameCount, water
        case analysisBitmapBitsPerComponent, scene
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        identity = try values.decode(NoiseAnalysisIdentity.self, forKey: .identity)
        chromaSigma = try values.decode(Double.self, forKey: .chromaSigma)
        luminanceSigma = try values.decode(Double.self, forKey: .luminanceSigma)
        confidence = try values.decode(Double.self, forKey: .confidence)
        validTiles = try values.decode(Int.self, forKey: .validTiles)
        frameCount = try values.decode(Int.self, forKey: .frameCount)
        water = try values.decodeIfPresent(WaterAnalysis.self, forKey: .water)
        analysisBitmapBitsPerComponent = try values.decodeIfPresent(Int.self, forKey: .analysisBitmapBitsPerComponent)
        // Optional preparatory observations must not prevent recovery of a working saved grade.
        scene = try? values.decode(SceneAnalysis.self, forKey: .scene)
    }
}

/// Value snapshot for future pure calibration. Construction performs no IO or rendering.
/// A nil analysis means unavailable/incompatible; confidence remains estimator evidence.
public struct SourceObservations: Sendable {
    public let kind: MediaKind
    public let source: SourceColorDescriptor?
    public let analysis: NoiseAnalysis?
    public let trim: VideoTrim?
    public var scene: SceneAnalysis? {
        guard let scene = analysis?.scene, scene.version == 1, scene.domain == "extended-linear-sRGB" else { return nil }
        return scene
    }

    public init(recipe: EditRecipe) {
        kind = recipe.kind
        source = recipe.sourceColor
        analysis = recipe.noiseAnalysis.flatMap { $0.identity.matches(recipe) ? $0 : nil }
        trim = recipe.kind == .video ? recipe.videoTrim : nil
    }
}

public struct EditRecipe: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var rendererVersion: Int?
    public var sourceColor: SourceColorDescriptor?
    public var technicalDetail: TechnicalDetail?
    public var noiseAnalysis: NoiseAnalysis?
    public var id = UUID()
    public var sourcePath: String
    public var kind: MediaKind
    public var color = ColorState()
    public var geometry = Geometry()
    public var masks: [EditMask] = []
    public var videoTrim = VideoTrim()
    public var videoCodec: VideoCodec = .h264
    public var outputFrame: OutputFrame?
    public var sourceFileSize: Int64?
    public var lastExportedAt: Date?
    public var lastModified = Date()

    public init(sourcePath: String, kind: MediaKind, mappingVersion: Int = 2) {
        self.sourcePath = sourcePath
        self.kind = kind
        self.schemaVersion = 6
        self.rendererVersion = 6
        self.color = ColorState(mappingVersion: mappingVersion)
        self.technicalDetail = TechnicalDetail()
    }

    public var hasUnexportedEdits: Bool {
        let edited = easyIsEdited || !color.manualDelta.isNeutral || !masks.isEmpty
            || geometry != Geometry() || videoTrim != VideoTrim() || outputFrame != nil
            || (rendererVersion ?? 1) >= 4 && (detail.colorNoise != 0 || detail.luminanceNoise != 0 || !detail.autoProtection)
            || (rendererVersion ?? 1) >= 6 && detail.sharpening != 0
        guard edited else { return false }
        guard let lastExportedAt else { return true }
        return lastModified > lastExportedAt
    }

    private var easyIsEdited: Bool { color.easy != EasySettings() }

    public var detail: TechnicalDetail {
        get { technicalDetail ?? TechnicalDetail() }
        set { technicalDetail = newValue }
    }

    public var hasSupportedVersions: Bool {
        (1...6).contains(schemaVersion) && (rendererVersion ?? 1) == schemaVersion
            && (schemaVersion < 5 ? color.underwaterMappingVersion == 1
                : schemaVersion == 5 ? color.underwaterMappingVersion == 2
                : [2, 3].contains(color.underwaterMappingVersion))
    }
}

public struct EditHistory: Codable, Sendable {
    public private(set) var current: EditRecipe
    public private(set) var undoStack: [EditRecipe] = []
    public private(set) var redoStack: [EditRecipe] = []

    public init(_ recipe: EditRecipe) { current = recipe }

    public mutating func setSourceColor(_ descriptor: SourceColorDescriptor) {
        let interpretation = descriptor.analysisInterpretation
        if current.sourceColor?.analysisInterpretation != interpretation { current.noiseAnalysis = nil }
        current.sourceColor = descriptor
        for index in undoStack.indices where undoStack[index].sourcePath == current.sourcePath {
            if undoStack[index].sourceColor?.analysisInterpretation != interpretation { undoStack[index].noiseAnalysis = nil }
            undoStack[index].sourceColor = descriptor
        }
        for index in redoStack.indices where redoStack[index].sourcePath == current.sourcePath {
            if redoStack[index].sourceColor?.analysisInterpretation != interpretation { redoStack[index].noiseAnalysis = nil }
            redoStack[index].sourceColor = descriptor
        }
    }

    public mutating func setNoiseAnalysis(_ analysis: NoiseAnalysis?) {
        current.noiseAnalysis = analysis
        for index in undoStack.indices {
            let applies = analysis.map { $0.identity.matches(undoStack[index]) }
                ?? (undoStack[index].sourcePath == current.sourcePath)
            if applies { undoStack[index].noiseAnalysis = analysis }
        }
        for index in redoStack.indices {
            let applies = analysis.map { $0.identity.matches(redoStack[index]) }
                ?? (redoStack[index].sourcePath == current.sourcePath)
            if applies { redoStack[index].noiseAnalysis = analysis }
        }
    }

    public mutating func apply(_ update: (inout EditRecipe) -> Void) {
        var next = current
        update(&next)
        guard next != current else { return }
        undoStack.append(current)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
        next.lastModified = Date()
        current = next
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        current = previous
        current.lastModified = Date()
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(current)
        current = next
        current.lastModified = Date()
    }

    public mutating func markExported() {
        current.lastExportedAt = Date()
    }
}
