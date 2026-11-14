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
    public var underwaterMappingVersion = 3
    public private(set) var waterColorContribution: AdjustmentVector?
    public private(set) var recoveryContribution: AdjustmentVector?
    public private(set) var lightContribution: AdjustmentVector?
    public private(set) var visibilityContribution: AdjustmentVector?

    public init(mappingVersion: Int = 3) { underwaterMappingVersion = mappingVersion }

    public mutating func setEasy(_ update: (inout EasySettings) -> Void, observations: SourceObservations? = nil) {
        // Preserve untouched contributions when a newer analysis snapshot becomes available.
        let previous = easy
        update(&easy)
        underwaterMappingVersion = 3
        if waterColorContribution == nil || easy.waterColor != previous.waterColor {
            waterColorContribution = WaterColorCalibration.evaluate(easy.waterColor, observations: observations)
        }
        if recoveryContribution == nil || easy.colorRecovery != previous.colorRecovery {
            recoveryContribution = EasyMapping.recovery(easy.colorRecovery, observations: observations)
        }
        if lightContribution == nil || easy.light != previous.light {
            lightContribution = EasyMapping.light(easy.light, observations: observations)
        }
        if visibilityContribution == nil || easy.visibility != previous.visibility {
            visibilityContribution = EasyMapping.visibility(easy.visibility, observations: observations)
        }
        base = (waterColorContribution ?? AdjustmentVector())
            .adding(recoveryContribution ?? AdjustmentVector())
            .adding(lightContribution ?? AdjustmentVector())
            .adding(visibilityContribution ?? AdjustmentVector())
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
        recoveryContribution = nil
        lightContribution = nil
        visibilityContribution = nil
    }
}

/// Current Easy calibration uses ordinary engine parameters, outside frame rendering.
public enum WaterColorCalibration {
    public static func evaluate(_ coordinate: Double, observations: SourceObservations?) -> AdjustmentVector {
        guard coordinate.isFinite, coordinate != 0 else { return AdjustmentVector() }
        let amount = EasyMapping.amount(coordinate)
        var steering = 0.0, blue = 0.0, aqua = 0.0, green = 0.0
        // Cast evidence is independent of identifying a smooth water region.
        let warm = EasyMapping.scene(observations)?.warm
        let warmth = EasyMapping.unit((warm?.warmPixelFraction ?? 0) / 0.25)
        let cast = warm.map { EasyMapping.unit($0.redDeficiency / 0.65) * (1 - 0.8 * warmth) } ?? 0.35
        let global = 0.2 + 0.8 * cast
        if observations?.source?.dynamicRange != .hlg, observations?.source?.dynamicRange != .pq,
           let water = observations?.scene?.water,
           [water.confidence, water.blue, water.aqua, water.green].allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) {
            let total = water.blue + water.aqua + water.green
            if total > 0 {
                blue = water.blue / total; aqua = water.aqua / total; green = water.green / total
                steering = water.confidence
            }
        }
        var result = AdjustmentVector()
        if coordinate > 0 {
            // A perceptible base remains when localization is uncertain; only extra steering uses it.
            result[.temperature] = -amount * global * (26 + 8 * steering * green)
            result[.tint] = amount * global * (6 - 22 * steering * blue + 20 * steering * green)
            result[.saturation] = amount * 6 * global
            result[.vibrance] = amount * 16 * global
            result[.greenHue] = amount * (12 * cast + 76 * steering * (green + 0.6 * aqua))
            result[.aquaHue] = amount * (40 + 36 * steering * (aqua + 0.6 * green) - 28 * steering * blue)
            // Broad aqua selection overlaps blue. Counter-steer its blue shoulder away from violet.
            result[.blueHue] = -amount * (14 * cast + 20 * steering * blue)
            result[.greenSaturation] = -amount * (8 * cast + 18 * steering * green)
            result[.aquaSaturation] = -amount * (8 + 12 * steering * aqua)
            result[.blueSaturation] = amount * global * (14 - 10 * steering * blue)
            result[.aquaLuminance] = amount * (5 + 6 * steering * aqua)
            result[.blueLuminance] = amount * (4 + 3 * steering * blue)
        } else {
            // Softening reduces existing chroma without inverse mixer hue rotation.
            // Chroma reduction needs no warm-channel amplification or new Auto-protection demand.
            result[.tint] = amount * global * (8 + 8 * steering * green)
            result[.saturation] = -amount * 18 * global
            result[.vibrance] = -amount * 20 * global
            result[.aquaSaturation] = -amount * (42 + 12 * cast + 8 * steering * aqua)
            result[.blueSaturation] = -amount * (50 + 14 * cast + 4 * steering * blue)
            result[.aquaLuminance] = amount * (4 + 2 * cast)
            result[.blueLuminance] = amount * (7 + 2 * cast)
        }
        return result
    }
}

public enum EasyMapping {
    fileprivate static func unit(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    /// A useful initial slope and a softer upper range, continuous through neutral.
    fileprivate static func amount(_ coordinate: Double) -> Double {
        let u = unit(abs(coordinate) / 100)
        return u * (1.6 - 0.6 * u)
    }

    fileprivate static func scene(_ observations: SourceObservations?) -> SceneAnalysis? {
        guard observations?.source?.dynamicRange != .hlg,
              observations?.source?.dynamicRange != .pq else { return nil }
        return observations?.scene
    }

    private static func noiseRisk(_ observations: SourceObservations?) -> Double {
        guard let noise = observations?.analysis, noise.confidence > 0 else { return 0.25 }
        return unit((max(noise.chromaSigma, noise.luminanceSigma) - 0.002) / 0.013) * unit(noise.confidence)
    }

    static func recovery(_ coordinate: Double, observations: SourceObservations?) -> AdjustmentVector {
        guard coordinate.isFinite, coordinate > 0 else { return AdjustmentVector() }
        let strength = amount(coordinate)
        var support = 0.3, warmth = 0.0
        if let warm = scene(observations)?.warm {
            warmth = unit(warm.warmPixelFraction / 0.25)
            // Confidence already includes usable-red and noise penalties. Soften their
            // compounded attenuation, retaining an explicit zero for absent red signal.
            let available = sqrt(unit(warm.usableRedFraction / 0.35))
            support = unit(warm.redDeficiency) * available * (0.25 + 0.75 * unit(warm.confidence))
                * (1 - 0.85 * warmth)
        }
        support *= 1 - 0.35 * noiseRisk(observations)
        var result = AdjustmentVector()
        result[.temperature] = strength * 80 * support
        result[.tint] = strength * 32 * support
        result[.saturation] = strength * 6 * support
        result[.vibrance] = strength * (6 + 30 * support) * (1 - 0.75 * warmth)
        result[.redSaturation] = strength * 70 * support
        result[.orangeSaturation] = strength * 80 * support
        result[.yellowSaturation] = strength * 26 * support
        result[.yellowHue] = -strength * 12 * support
        result[.redLuminance] = strength * 6 * support
        result[.orangeLuminance] = strength * 8 * support
        result[.aquaSaturation] = -strength * 8 * support
        result[.blueSaturation] = -strength * 12 * support
        return result
    }

    static func light(_ coordinate: Double, observations: SourceObservations?) -> AdjustmentVector {
        guard coordinate.isFinite, coordinate != 0 else { return AdjustmentVector() }
        let strength = amount(coordinate)
        var result = AdjustmentVector()
        if coordinate > 0 {
            let tone = scene(observations)?.tone
            let confidence = unit(tone?.confidence ?? 0)
            let darkness = confidence * (1 - sqrt(unit((tone?.p50 ?? 0.12) / 0.12)))
            let highlights = confidence * unit(tone?.highlightRiskFraction ?? 0)
            let bright = confidence * unit(((tone?.p95 ?? 0.3) - 0.3) / 0.5)
            result[.exposure] = strength * (1.4 - 0.55 * bright) * (1 - 0.25 * darkness) * (1 - 0.35 * highlights)
            result[.shadows] = strength * 32 * (1 - 0.5 * darkness) * (1 - 0.65 * noiseRisk(observations))
            result[.highlights] = -strength * (22 + 24 * bright + 12 * highlights)
            result[.contrast] = strength * 5
            result[.whites] = strength * 6 * (1 - bright) * (1 - highlights)
        } else {
            result[.exposure] = -strength * 1.8
            result[.shadows] = -strength * 18
            result[.highlights] = -strength * 8
            result[.blacks] = -strength * 7
        }
        return result
    }

    static func visibility(_ coordinate: Double, observations: SourceObservations?) -> AdjustmentVector {
        guard coordinate.isFinite, coordinate > 0 else { return AdjustmentVector() }
        let strength = amount(coordinate)
        let profile = scene(observations)
        let water = unit(profile?.water?.confidence ?? 0)
        let spread = unit((profile?.tone.p95 ?? 0.6) - (profile?.tone.p05 ?? 0))
        let lowContrast = unit((0.55 - spread) / 0.45) * unit(profile?.tone.confidence ?? 0)
        let risk = noiseRisk(observations)
        var result = AdjustmentVector()
        result[.contrast] = strength * (26 - 8 * water * lowContrast)
        result[.blacks] = -strength * (7 - 3 * risk)
        result[.highlights] = -strength * 7
        result[.clarity] = strength * 36 * (1 - 0.6 * risk)
        result[.dehaze] = strength * 20 * water * (0.35 + 0.65 * lowContrast) * (1 - 0.65 * risk)
        return result
    }

    public static func evaluate(_ easy: EasySettings, observations: SourceObservations? = nil) -> AdjustmentVector {
        WaterColorCalibration.evaluate(easy.waterColor, observations: observations)
            .adding(recovery(easy.colorRecovery, observations: observations))
            .adding(light(easy.light, observations: observations))
            .adding(visibility(easy.visibility, observations: observations))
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
        version = (recipe.rendererVersion ?? 1) >= 5 ? 3 : 1
        sourcePath = recipe.sourcePath
        self.fileSize = fileSize
        self.modificationTime = modificationTime
        sourceColor = recipe.sourceColor?.analysisInterpretation
        trim = recipe.kind == .video ? recipe.videoTrim : nil
    }

    public func matches(_ recipe: EditRecipe) -> Bool {
        version == ((recipe.rendererVersion ?? 1) >= 5 ? 3 : 1) && sourcePath == recipe.sourcePath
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
        guard let scene = analysis?.scene, scene.version == 2, scene.domain == "extended-linear-sRGB" else { return nil }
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
    /// An edit begun without analysis keeps that rendering choice until another deliberate edit.
    public var renderWithAnalysis: Bool?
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

    public init(sourcePath: String, kind: MediaKind, mappingVersion: Int = 3) {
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
            && (1...3).contains(color.underwaterMappingVersion)
    }
}

public struct EditHistory: Codable, Sendable {
    public private(set) var current: EditRecipe
    public private(set) var undoStack: [EditRecipe] = []
    public private(set) var redoStack: [EditRecipe] = []

    public init(_ recipe: EditRecipe) { current = recipe }

    public mutating func setSourceColor(_ descriptor: SourceColorDescriptor) {
        let interpretation = descriptor.analysisInterpretation
        if current.sourceColor?.analysisInterpretation != interpretation {
            current.noiseAnalysis = nil
            current.renderWithAnalysis = false
        }
        current.sourceColor = descriptor
        for index in undoStack.indices where undoStack[index].sourcePath == current.sourcePath {
            if undoStack[index].sourceColor?.analysisInterpretation != interpretation {
                undoStack[index].noiseAnalysis = nil
                undoStack[index].renderWithAnalysis = false
            }
            undoStack[index].sourceColor = descriptor
        }
        for index in redoStack.indices where redoStack[index].sourcePath == current.sourcePath {
            if redoStack[index].sourceColor?.analysisInterpretation != interpretation {
                redoStack[index].noiseAnalysis = nil
                redoStack[index].renderWithAnalysis = false
            }
            redoStack[index].sourceColor = descriptor
        }
    }

    public mutating func setNoiseAnalysis(_ analysis: NoiseAnalysis?) {
        current.noiseAnalysis = analysis
        if analysis == nil { current.renderWithAnalysis = false }
        for index in undoStack.indices {
            let applies = analysis.map { $0.identity.matches(undoStack[index]) }
                ?? (undoStack[index].sourcePath == current.sourcePath)
            if applies {
                undoStack[index].noiseAnalysis = analysis
                if analysis == nil { undoStack[index].renderWithAnalysis = false }
            }
        }
        for index in redoStack.indices {
            let applies = analysis.map { $0.identity.matches(redoStack[index]) }
                ?? (redoStack[index].sourcePath == current.sourcePath)
            if applies {
                redoStack[index].noiseAnalysis = analysis
                if analysis == nil { redoStack[index].renderWithAnalysis = false }
            }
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
