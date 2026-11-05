import Foundation

/// Source statistics in extended-linear-sRGB, never a grading prescription.
public struct SceneAnalysis: Codable, Equatable, Sendable {
    public struct Water: Codable, Equatable, Sendable {
        public let blue: Double
        public let aqua: Double
        public let green: Double
        public let coverage: Double
        public let spatialConsistency: Double
        public let boundarySupport: Double
        public let hueConsistency: Double
        public let confidence: Double
    }
    public struct WarmChannel: Codable, Equatable, Sendable {
        public let redDeficiency: Double
        public let usableRedFraction: Double
        public let warmPixelFraction: Double
        public let confidence: Double
    }
    public struct Tone: Codable, Equatable, Sendable {
        public let p05: Double
        public let p50: Double
        public let p95: Double
        public let shadowFraction: Double
        public let highlightRiskFraction: Double
        public let confidence: Double
    }
    public var version = 2
    public var domain = "extended-linear-sRGB"
    public let water: Water?
    public let warm: WarmChannel
    public let tone: Tone
    public let sampleCount: Int
    public let frameCount: Int
}

public enum SceneEstimator {
    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    private static func percentile(_ histogram: [Int], count: Int, fraction: Double) -> Double {
        let target = max(1, Int(ceil(Double(count) * fraction)))
        var total = 0
        for i in histogram.indices {
            total += histogram[i]
            if total >= target { return Double(i) / Double(histogram.count - 1) }
        }
        return 1
    }

    /// At most 96×64 samples from the overview already read for noise/water analysis.
    public static func frame(_ pixels: [Float], width: Int, height: Int) -> SceneAnalysis? {
        guard width >= 16, height >= 16, pixels.count >= width * height * 4 else { return nil }
        let columns = min(96, width), rows = min(64, height)
        var histogram = [Int](repeating: 0, count: 1024)
        var redRatios = [Int](repeating: 0, count: 128)
        var count = 0, usableRed = 0, warm = 0, shadows = 0, highlights = 0
        var waterCount = 0, boundaryWater = 0, boundaryCount = 0
        var blue = 0.0, aqua = 0.0, green = 0.0, smoothTotal = 0.0, chromaTotal = 0.0
        var hueTotal = 0.0, hueSquaredTotal = 0.0
        var cells = Set<Int>()
        func luma(_ x: Int, _ y: Int) -> Double {
            let i = (min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))) * 4
            return 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let x = min(width - 1, (2 * column + 1) * width / (2 * columns))
                let y = min(height - 1, (2 * row + 1) * height / (2 * rows))
                let i = (y * width + x) * 4
                let r = Double(pixels[i]), g = Double(pixels[i + 1]), b = Double(pixels[i + 2])
                guard pixels[i + 3] >= 0.98, r.isFinite, g.isFinite, b.isFinite else { continue }
                let luminance = max(0, 0.2126 * r + 0.7152 * g + 0.0722 * b)
                count += 1
                histogram[Int((clamp(luminance) * 1023).rounded())] += 1
                redRatios[Int((clamp(max(0, r) / max(0.001, (g + b) / 2)) * 127).rounded())] += 1
                if luminance < 0.005 { shadows += 1 }
                if max(r, max(g, b)) >= 0.995 { highlights += 1 }
                if r > 0.01 && r < 0.98 { usableRed += 1 }
                if r > 0.02 && r > max(g, b) * 1.05 { warm += 1 }
                let boundary = column < columns / 8 || column >= columns * 7 / 8 || row < rows / 8 || row >= rows * 7 / 8
                if boundary { boundaryCount += 1 }
                let maximum = max(r, max(g, b)), minimum = min(r, min(g, b)), delta = maximum - minimum
                guard luminance > 0.015, luminance < 0.75, minimum > -0.02, maximum < 0.98,
                      delta > 0.025, r < max(g, b) * 0.8 else { continue }
                // Relative local variation rejects texture without another image pass.
                let variation = [luma(x - 5, y), luma(x + 5, y), luma(x, y - 5), luma(x, y + 5)]
                    .reduce(0) { $0 + abs($1 - luminance) } / (4 * max(0.02, luminance))
                guard variation.isFinite, variation < 0.12 else { continue }
                // Managed wide/extended values may have a small negative weak channel.
                let chroma = maximum - max(0, minimum)
                let hue = maximum == g ? 60 * ((max(0, b) - max(0, r)) / chroma + 2)
                    : 60 * ((max(0, r) - max(0, g)) / chroma + 4)
                guard hue >= 100, hue <= 260 else { continue }
                let blueWeight = clamp((hue - 180) / 60)
                let greenWeight = clamp((180 - hue) / 60)
                blue += blueWeight; green += greenWeight; aqua += 1 - blueWeight - greenWeight
                hueTotal += hue
                hueSquaredTotal += hue * hue
                waterCount += 1
                if boundary { boundaryWater += 1 }
                smoothTotal += 1 - variation / 0.12
                chromaTotal += clamp((chroma / maximum - 0.1) / 0.3)
                cells.insert((row * 4 / rows) * 6 + column * 6 / columns)
            }
        }
        guard count >= 32 else { return nil }
        let valid = Double(count) / Double(rows * columns)
        let middle = percentile(histogram, count: count, fraction: 0.5)
        let redFraction = Double(usableRed) / Double(count)
        let tone = SceneAnalysis.Tone(p05: percentile(histogram, count: count, fraction: 0.05), p50: middle,
                                      p95: percentile(histogram, count: count, fraction: 0.95),
                                      shadowFraction: Double(shadows) / Double(count),
                                      highlightRiskFraction: Double(highlights) / Double(count), confidence: valid)
        let warmObservation = SceneAnalysis.WarmChannel(redDeficiency: 1 - percentile(redRatios, count: count, fraction: 0.5),
            usableRedFraction: redFraction, warmPixelFraction: Double(warm) / Double(count),
            confidence: valid * sqrt(redFraction) * clamp(middle / 0.04))
        var water: SceneAnalysis.Water?
        if waterCount >= 8 {
            let n = Double(waterCount), coverage = n / Double(count)
            let consistency = Double(cells.count) / 24 * smoothTotal / n
            let boundary = Double(boundaryWater) / Double(max(1, boundaryCount))
            let hueSpread = sqrt(max(0, hueSquaredTotal / n - pow(hueTotal / n, 2)))
            let hueConsistency = 1 - clamp(hueSpread / 60)
            // Brightness variation is not hue uncertainty. Independent spatial/hue evidence
            // avoids the old RGB-median gate rejecting coherent water around a textured reef.
            // Green foreground remains ambiguous even when locally smooth.
            let ambiguity = 1 - 0.8 * green / n
            let confidence = min(0.8, clamp(coverage / 0.35) * consistency
                * clamp(boundary / 0.35) * hueConsistency * ambiguity * chromaTotal / n)
            water = SceneAnalysis.Water(blue: blue / n, aqua: aqua / n, green: green / n,
                coverage: coverage, spatialConsistency: consistency, boundarySupport: boundary,
                hueConsistency: hueConsistency, confidence: confidence)
        }
        return SceneAnalysis(water: water, warm: warmObservation, tone: tone, sampleCount: count, frameCount: 1)
    }

    /// Median across the same three source frames; disagreement lowers confidence, never animates a grade.
    public static func summarize(_ frames: [SceneAnalysis], noise: NoiseAnalysis) -> SceneAnalysis? {
        guard !frames.isEmpty else { return nil }
        let toneMiddle = median(frames.map { $0.tone.p50 })
        let agreement = 1 - clamp(median(frames.map { abs($0.tone.p50 - toneMiddle) }) / 0.2)
        let tone = SceneAnalysis.Tone(p05: median(frames.map { $0.tone.p05 }), p50: toneMiddle,
            p95: median(frames.map { $0.tone.p95 }), shadowFraction: median(frames.map { $0.tone.shadowFraction }),
            highlightRiskFraction: median(frames.map { $0.tone.highlightRiskFraction }),
            confidence: median(frames.map { $0.tone.confidence }) * agreement)
        let noisePenalty = noise.confidence > 0 ? 1 - 0.6 * clamp(max(noise.chromaSigma, noise.luminanceSigma) / 0.02) : 0.5
        let warm = SceneAnalysis.WarmChannel(redDeficiency: median(frames.map { $0.warm.redDeficiency }),
            usableRedFraction: median(frames.map { $0.warm.usableRedFraction }),
            warmPixelFraction: median(frames.map { $0.warm.warmPixelFraction }),
            confidence: median(frames.map { $0.warm.confidence }) * noisePenalty * agreement)
        let waters = frames.compactMap(\.water)
        var water: SceneAnalysis.Water?
        if !waters.isEmpty {
            let blue = median(waters.map(\.blue)), aqua = median(waters.map(\.aqua)), green = median(waters.map(\.green))
            let total = blue + aqua + green
            if total > 0 {
                let spread = median(waters.map { abs($0.blue - blue) + abs($0.green - green) + abs($0.aqua - aqua) }) / 2
                water = SceneAnalysis.Water(blue: blue / total, aqua: aqua / total, green: green / total,
                    coverage: median(waters.map(\.coverage)), spatialConsistency: median(waters.map(\.spatialConsistency)),
                    boundarySupport: median(waters.map(\.boundarySupport)),
                    hueConsistency: median(waters.map(\.hueConsistency)),
                    confidence: median(waters.map(\.confidence)) * (1 - clamp(spread)) * Double(waters.count) / Double(frames.count))
            }
        }
        return SceneAnalysis(water: water, warm: warm, tone: tone,
                             sampleCount: frames.reduce(0) { $0 + $1.sampleCount }, frameCount: frames.count)
    }
}
