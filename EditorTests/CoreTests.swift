import XCTest
import CoreImage
import AppKit
import EditorCore

final class CoreTests: XCTestCase {
    func testSparseBrushPathCoversSegmentsAndCorners() {
        var mask = EditMask(name: "Sparse drag", kind: .brush)
        mask.strokes = [BrushStroke(operation: .add, points: [NormalizedPoint(0.1, 0.2),
            NormalizedPoint(0.8, 0.2), NormalizedPoint(0.8, 0.8)], size: 0.06, feather: 0.35)]
        let pixels = floatPixels(MaskRenderer.alphaImage(for: mask, extent: CGRect(x: 0, y: 0, width: 256, height: 256)))
        for point in [NormalizedPoint(0.1, 0.2), NormalizedPoint(0.4, 0.2),
                      NormalizedPoint(0.8, 0.2), NormalizedPoint(0.8, 0.5), NormalizedPoint(0.8, 0.8)] {
            let i = ((255 - Int(point.y * 256)) * 256 + Int(point.x * 256)) * 4
            XCTAssertGreaterThan(pixels[i], 0.95, "A sparse drag must include its connecting segments")
        }
        XCTAssertLessThan(pixels[(128 * 256 + 128) * 4], 0.01)
    }

    func testContinuousBrushEraseFeatherAndLegacyDecoding() throws {
        var mask = EditMask(name: "Path", kind: .brush)
        let stroke = BrushStroke(operation: .add, points: [NormalizedPoint(0.1,0.5),NormalizedPoint(0.9,0.5)], size: 0.2, feather: 0.5)
        let encoder = JSONEncoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(stroke)) as? [String:Any])
        json.removeValue(forKey: "continuous")
        let old = try JSONDecoder().decode(BrushStroke.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.continuous)
        mask.strokes = [old]
        let extent = CGRect(x:0,y:0,width:100,height:100)
        XCTAssertEqual(floatPixels(MaskRenderer.alphaImage(for:mask,extent:extent))[(50*100+50)*4],0)
        mask.strokes = [stroke]
        let pixels = floatPixels(MaskRenderer.alphaImage(for:mask,extent:extent))
        XCTAssertGreaterThan(pixels[(50*100+50)*4],0.99)
        XCTAssertGreaterThan(pixels[(57*100+50)*4],0.05)
        XCTAssertLessThan(pixels[(57*100+50)*4],0.9)
        mask.strokes.append(BrushStroke(operation:.erase,points:[NormalizedPoint(0.5,0.3),NormalizedPoint(0.5,0.7)],size:0.06,feather:0.2))
        let erased = floatPixels(MaskRenderer.alphaImage(for:mask,extent:extent))
        XCTAssertEqual(erased[(50*100+50)*4],0)
        XCTAssertGreaterThan(erased[(50*100+30)*4],0.99)
        let inverse = mask.invertedCopy()
        let inv = floatPixels(MaskRenderer.alphaImage(for:inverse,extent:extent))
        for i in stride(from:0,to:inv.count,by:4) { XCTAssertEqual(inv[i]+erased[i],1,accuracy:0.001) }
        XCTAssertEqual(try JSONDecoder().decode(EditMask.self,from:encoder.encode(mask)),mask)
    }

    func testCanvasProjectionClipsExitAndRoundTripsZoomCropRotation() {
        var geometry = Geometry(); geometry.aspect = .fourFive; geometry.rotateQuarterTurns = 1; geometry.straightenDegrees = 7
        let frame = OutputFrame(width:1080,height:1920,mode:.fit)
        for zoom in [1.0,2.5,4.0] {
            let p = CanvasProjection(sourceSize:CGSize(width:4000,height:3000),geometry:geometry,frame:frame,
                                     viewSize:CGSize(width:800,height:600),zoom:zoom,pan:CGSize(width:30,height:-20))
            for point in [NormalizedPoint(0.5,0.5),NormalizedPoint(0.4,0.6)] {
                let restored=p.sourcePoint(p.viewPoint(point))
                XCTAssertEqual(restored.x,point.x,accuracy:1e-8); XCTAssertEqual(restored.y,point.y,accuracy:1e-8)
            }
            let center=CGPoint(x:p.paintRect.midX,y:p.paintRect.midY)
            let end=CGPoint(x:1500,y:center.y)
            let clipped=p.clippedSegment(from:center,to:end)
            XCTAssertNotNil(clipped)
            if let (_,b)=clipped { XCTAssertLessThanOrEqual(p.viewPoint(b).x,p.paintRect.maxX+0.001) }
            XCTAssertNil(p.clippedSegment(from:CGPoint(x:-100,y:-100),to:CGPoint(x:-50,y:-50)))
        }
    }

    func testEasySubjectBaseIsNeutralContinuousLocalAndAdditive() throws {
        var mask=EditMask(name:"Easy",kind:.subject); mask.subjectEnhancement=0
        let source=CIImage(color:CIColor(red:0.35,green:0.4,blue:0.5,alpha:1)).cropped(to:CGRect(x:0,y:0,width:64,height:32))
        let context=CIContext()
        let matte=CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:32,height:32))
            .composited(over:CIImage(color:.black).cropped(to:source.extent))
        mask.mattePNG=try context.pngRepresentation(of:matte,format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!)
        var recipe=EditRecipe(sourcePath:"/test.jpg",kind:.photo)
        let neutral=floatPixels(RenderPlan(recipe:recipe).grade(source))
        recipe.masks=[mask]
        XCTAssertEqual(floatPixels(RenderPlan(recipe:recipe).grade(source)),neutral)
        var center:[Double:Float]=[:]
        for amount in [-100.0,-50,-25,-0.001,0,0.001,25,50,100] {
            mask.subjectEnhancement=amount; recipe.masks=[mask]
            let out=floatPixels(RenderPlan(recipe:recipe).grade(source))
            XCTAssertTrue(out.allSatisfy(\.isFinite))
            center[amount]=out[(16*64+16)*4]
            for y in 0..<32 { for x in 40..<64 { for c in 0..<4 {
                XCTAssertEqual(out[(y*64+x)*4+c],neutral[(y*64+x)*4+c],accuracy:0.0002)
            } } }
        }
        XCTAssertLessThan(center[-50]!,center[0]!); XCTAssertGreaterThan(center[50]!,center[0]!)
        XCTAssertEqual(center[-0.001]!,center[0]!,accuracy:0.0001); XCTAssertEqual(center[0.001]!,center[0]!,accuracy:0.0001)
        mask.subjectEnhancement=50; mask.setEffective(.exposure,to:0.7)
        let delta=mask.adjustment[.exposure]
        mask.subjectEnhancement = -50
        XCTAssertEqual(mask.effectiveAdjustment[.exposure],mask.subjectBase[.exposure]+delta,accuracy:1e-8)
        XCTAssertNil(mask.invertedCopy().subjectEnhancement)
        XCTAssertTrue(mask.invertedCopy().effectiveAdjustment.isNeutral)
        XCTAssertEqual(try JSONDecoder().decode(EditMask.self,from:JSONEncoder().encode(mask)),mask)
        let black=CIImage(color:.black).cropped(to:source.extent)
        mask.mattePNG=try context.pngRepresentation(of:black,format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!)
        let empty=floatPixels(MaskRenderer.alphaImage(for:mask,extent:source.extent))
        XCTAssertTrue(stride(from:0,to:empty.count,by:4).allSatisfy { empty[$0] == 0 },"Matte reuse must follow content, never a stale mask ID")
    }

    func testClarityProtectsNoisyShadowsWithoutFlatteningStrongEdges() {
        let width = 256, height = 128
        var pixels = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // Encoded noise in a dark patch beside a real, much stronger edge.
                let seed = (x * 73856093) ^ (y * 19349663)
                let noise = Float(seed % 1009) / 1008 * 0.032 - 0.016
                let encoded: Float = (x < 128 ? 0.15 : 0.27) + noise
                let linear = pow((encoded + 0.055) / 1.055, 2.4)
                let offset = (y * width + x) * 4
                let alpha: Float = x < 4 ? 0 : x < 8 ? 0.5 : 1
                for c in 0..<3 { pixels[offset + c] = linear * alpha }
                pixels[offset + 3] = alpha
            }
        }
        let source = CIImage(bitmapData: pixels.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
                             size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: linearSpace)
        var recipe = EditRecipe(sourcePath: "/noisy-shadow", kind: .photo)
        recipe.detail.autoProtection = false // Isolate Clarity, not the source bilateral pass.
        recipe.color.setEffective(.clarity, to: 80)
        let unprotected = floatPixels(RenderPlan(recipe: recipe).grade(source))
        recipe.noiseAnalysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                             chromaSigma: 0, luminanceSigma: 0.008,
                                             confidence: 1, validTiles: 12, frameCount: 1)
        let protected = floatPixels(RenderPlan(recipe: recipe).grade(source)), original = floatPixels(source)
        func addedDetail(_ values: [Float], _ xs: Range<Int>) -> Double {
            var sum = 0.0
            for y in 16..<112 { for x in xs {
                let i = (y * width + x) * 4
                sum += Double(abs(values[i] - original[i]))
            } }
            return sum / Double(96 * xs.count)
        }
        let flatBefore = addedDetail(unprotected, 16..<112), flatAfter = addedDetail(protected, 16..<112)
        let edgeBefore = addedDetail(unprotected, 126..<130), edgeAfter = addedDetail(protected, 126..<130)
        print("ENGINE05_CLARITY flat=\(flatBefore)->\(flatAfter) edge=\(edgeBefore)->\(edgeAfter)")
        XCTAssertGreaterThan(flatBefore, 0.00001)
        XCTAssertLessThan(flatAfter, flatBefore * 0.5)
        XCTAssertGreaterThan(edgeAfter, edgeBefore * 0.85)
        XCTAssertGreaterThan(edgeAfter, 0.0001)
        XCTAssertTrue(protected.allSatisfy(\.isFinite))
        for y in 0..<height { for x in 0..<width {
            let i = (y * width + x) * 4
            XCTAssertEqual(protected[i + 3], original[i + 3], accuracy: 0.000001)
            XCTAssertEqual(protected[i], protected[i + 1], accuracy: 0.000001)
            XCTAssertEqual(protected[i], protected[i + 2], accuracy: 0.000001)
            if x < 8 { XCTAssertEqual(protected[i], original[i], accuracy: 0.000001) }
        } }
        // Frozen absence of evidence must still select the original no-analysis behavior.
        recipe.renderWithAnalysis = false
        XCTAssertEqual(floatPixels(RenderPlan(recipe: recipe).grade(source)), unprotected)
        recipe.color.setEffective(.clarity, to: 0)
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
    }

    func testLowConfidenceWaterRetainsSignedResponseAndSmoothEditing() throws {
        let rgb: (Float, Float, Float) = (0.03, 0.16, 0.35)
        var recipe = EditRecipe(sourcePath: "/blue", kind: .photo)
        var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                     chromaSigma: 0.01, luminanceSigma: 0.01, confidence: 1, validTiles: 12, frameCount: 1)
        analysis.scene = scene { _, _ in rgb }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(analysis)) as? [String: Any])
        var profile = try XCTUnwrap(object["scene"] as? [String: Any])
        var water = try XCTUnwrap(profile["water"] as? [String: Any])
        let source = CIImage(color: try XCTUnwrap(CIColor(red: CGFloat(rgb.0), green: CGFloat(rgb.1), blue: CGFloat(rgb.2), colorSpace: linearSpace)))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let neutral = floatPixels(RenderPlan(recipe: recipe).grade(source))
        for confidence in [0.0, 0.002, 0.8] {
            water["confidence"] = confidence; profile["water"] = water; object["scene"] = profile
            recipe.noiseAnalysis = try JSONDecoder().decode(NoiseAnalysis.self, from: JSONSerialization.data(withJSONObject: object))
            let observations = SourceObservations(recipe: recipe)
            var lastDifference = 0.0
            for coordinate in [-20.0, -40, -60] {
                recipe.color.setEasy({ $0.waterColor = coordinate }, observations: observations)
                let demand = NoiseProtection.demand(adjustment: recipe.color.effective, detail: recipe.detail, analysis: recipe.noiseAnalysis)
                XCTAssertEqual(demand.color, 0); XCTAssertEqual(demand.luminance, 0)
                let pixels = floatPixels(RenderPlan(recipe: recipe).grade(source))
                let difference = (0..<3).reduce(0.0) { $0 + Double(abs(pixels[$1] - neutral[$1])) } / 3
                XCTAssertGreaterThan(difference, max(0.005, lastDifference))
                XCTAssertGreaterThan(pixels[2], pixels[1]); XCTAssertGreaterThan(pixels[1], pixels[0])
                lastDifference = difference
            }
            for coordinate in [-0.01, 0.0, 0.01, 25, 70, 100] {
                recipe.color.setEasy({ $0.waterColor = coordinate }, observations: observations)
                let pixels = floatPixels(RenderPlan(recipe: recipe).grade(source))
                XCTAssertTrue(pixels.allSatisfy(\.isFinite))
                if abs(coordinate) <= 0.01 {
                    for c in 0..<3 { XCTAssertEqual(pixels[c], neutral[c], accuracy: 0.001) }
                } else {
                    XCTAssertGreaterThan(pixels[2], pixels[1]); XCTAssertGreaterThan(pixels[1], pixels[0])
                }
            }
        }
    }

    func testRecoveryDoesNotInventRedOrOverdriveNoisySignal() throws {
        func recipe(_ r: Float, sigma: Double) -> EditRecipe {
            var recipe = EditRecipe(sourcePath: "/red", kind: .photo)
            var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                         chromaSigma: sigma, luminanceSigma: sigma, confidence: 1, validTiles: 12, frameCount: 1)
            analysis.scene = scene { _, _ in (r, 0.16, 0.3) }
            recipe.noiseAnalysis = analysis
            recipe.color.setEasy({ $0.colorRecovery = 100 }, observations: SourceObservations(recipe: recipe))
            return recipe
        }
        let absent = recipe(0, sigma: 0.002), available = recipe(0.04, sigma: 0.002), noisy = recipe(0.04, sigma: 0.02)
        for p in [Parameter.temperature, .tint, .redSaturation, .orangeSaturation] {
            XCTAssertEqual(absent.color.base[p], 0)
            XCTAssertGreaterThan(available.color.base[p], noisy.color.base[p])
            XCTAssertGreaterThan(noisy.color.base[p], 0)
        }
        let missing = CIImage(color: try XCTUnwrap(CIColor(red: 0, green: 0.16, blue: 0.3, colorSpace: linearSpace)))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let pixels = floatPixels(RenderPlan(recipe: absent).grade(missing))
        XCTAssertLessThan(pixels[0], 0.001)
        XCTAssertTrue(pixels.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(available.color.base[.temperature], 20)
        var weak = recipe(0.002, sigma: 0.02)
        var input = [Float](repeating: 1, count: 64 * 64 * 4)
        for i in 0..<(64 * 64) {
            input[i * 4] = 0.002 + 0.0005 * sin(Float(i))
            input[i * 4 + 1] = 0.16; input[i * 4 + 2] = 0.3
        }
        let image = CIImage(bitmapData: input.withUnsafeBytes { Data($0) }, bytesPerRow: 64 * 16,
                            size: CGSize(width: 64, height: 64), format: .RGBAf, colorSpace: linearSpace)
        let recovered = floatPixels(RenderPlan(recipe: weak).grade(image))
        weak.color.resetEasy()
        let baseline = floatPixels(RenderPlan(recipe: weak).grade(image))
        func redRange(_ pixels: [Float]) -> Float {
            let red = stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }
            return red.max()! - red.min()!
        }
        XCTAssertTrue(recovered.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1.001 })
        XCTAssertLessThanOrEqual(redRange(recovered), redRange(baseline) * 2 + 0.0001)
    }

    func testAdaptiveEasyHueRampAlphaAndPhotoVideoSemantics() throws {
        let width = 512, height = 64
        var pixels = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 8..<width {
                let h = Double(x - 8) / Double(width - 9) * 6
                let sector = min(5, Int(h)), fraction = Float(h - Double(sector))
                let rise = 0.02 + 0.3 * fraction, fall = 0.32 - 0.3 * fraction
                let colors: [(Float, Float, Float)] = [(0.32, rise, 0.02), (fall, 0.32, 0.02),
                    (0.02, 0.32, rise), (0.02, fall, 0.32), (rise, 0.02, 0.32), (0.32, 0.02, fall)]
                let rgb = colors[sector], i = (y * width + x) * 4
                let alpha: Float = x < 16 ? 0.5 : 1
                pixels[i] = rgb.0 * alpha; pixels[i + 1] = rgb.1 * alpha
                pixels[i + 2] = rgb.2 * alpha; pixels[i + 3] = alpha
            }
        }
        let source = CIImage(bitmapData: pixels.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
                             size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: linearSpace)
        var photo = EditRecipe(sourcePath: "/ramp", kind: .photo)
        var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: photo, fileSize: 1, modificationTime: 1),
                                     chromaSigma: 0.003, luminanceSigma: 0.002, confidence: 1, validTiles: 12, frameCount: 1,
                                     water: WaterAnalysis(red: 0.03, green: 0.12, blue: 0.32, confidence: 0.5, samples: 100, frameCount: 1))
        analysis.scene = scene { _, _ in (0.03, 0.12, 0.32) }
        photo.noiseAnalysis = analysis
        photo.color.setEasy({ $0.waterColor = 70; $0.colorRecovery = 70; $0.light = 70; $0.visibility = 70 }, observations: SourceObservations(recipe: photo))
        let rendered = floatPixels(RenderPlan(recipe: photo).grade(source))
        XCTAssertTrue(rendered.allSatisfy(\.isFinite))
        for x in 0..<width {
            XCTAssertEqual(rendered[x * 4 + 3], pixels[x * 4 + 3], accuracy: 0.001)
            if x > 20 {
                for channel in 0..<3 {
                    XCTAssertLessThan(abs(rendered[x * 4 + channel] - rendered[(x - 1) * 4 + channel]), 0.04)
                }
            }
        }
        var video = photo
        video.kind = .video; video.videoTrim.startSeconds = 0.2; video.videoTrim.endSeconds = 1.2
        let identity = NoiseAnalysisIdentity(recipe: video, fileSize: 1, modificationTime: 1)
        video.noiseAnalysis?.identity = identity
        XCTAssertEqual(EasyMapping.evaluate(photo.color.easy, observations: SourceObservations(recipe: photo)),
                       EasyMapping.evaluate(photo.color.easy, observations: SourceObservations(recipe: video)))
        video.videoTrim.startSeconds = 0.3
        XCTAssertNil(SourceObservations(recipe: video).analysis)
        XCTAssertEqual(video.color, photo.color)
        video.noiseAnalysis?.identity.version = 2
        XCTAssertNil(SourceObservations(recipe: video).analysis)
    }

    func testCurrentEasyCalibrationSafeguardsAndFrozenContributions() throws {
        var recipe = EditRecipe(sourcePath: "/test", kind: .photo)
        var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                     chromaSigma: 0.002, luminanceSigma: 0.002, confidence: 1, validTiles: 12, frameCount: 1)
        analysis.scene = scene { _, _ in (0.04, 0.2, 0.28) }
        recipe.noiseAnalysis = analysis
        let observations = SourceObservations(recipe: recipe)
        var settings = EasySettings()
        XCTAssertTrue(EasyMapping.evaluate(settings, observations: observations).isNeutral)
        settings.colorRecovery = 70
        let recoverable = EasyMapping.evaluate(settings, observations: observations)
        analysis.scene = scene { _, _ in (0, 0.12, 0.32) }
        recipe.noiseAnalysis = analysis
        let missingRed = EasyMapping.evaluate(settings, observations: SourceObservations(recipe: recipe))
        XCTAssertEqual(missingRed[.redSaturation], 0)
        XCTAssertGreaterThan(recoverable[.redSaturation], 5)
        analysis.scene = scene { _, _ in (0.5, 0.25, 0.1) }
        recipe.noiseAnalysis = analysis
        let warm = EasyMapping.evaluate(settings, observations: SourceObservations(recipe: recipe))
        XCTAssertEqual(warm[.temperature], 0)
        XCTAssertEqual(warm[.redSaturation], 0)
        XCTAssertLessThan(warm[.vibrance], recoverable[.vibrance])
        var history = EditHistory(recipe)
        history.apply { $0.color.setEasy({ $0.waterColor = 40; $0.colorRecovery = 40; $0.light = 40; $0.visibility = 40 }, observations: observations) }
        let initial = history.current.color
        history.apply { $0.color.setEasy { $0.waterColor = 70 } }
        XCTAssertEqual(history.current.color.recoveryContribution, initial.recoveryContribution)
        XCTAssertEqual(history.current.color.lightContribution, initial.lightContribution)
        XCTAssertEqual(history.current.color.visibilityContribution, initial.visibilityContribution)
        history.undo(); XCTAssertEqual(history.current.color, initial)
        history.redo()
        let saved = try JSONDecoder().decode(EditHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(saved.current.color, history.current.color)
        history.apply { $0.color.setEffective(.exposure, to: 1); $0.color.resetEasy() }
        XCTAssertNil(history.current.color.recoveryContribution)
        XCTAssertNil(history.current.color.lightContribution)
        XCTAssertNil(history.current.color.visibilityContribution)
        for parameter in Parameter.allCases {
            XCTAssertEqual(history.current.color.effective[parameter], history.current.color.manualDelta[parameter])
        }
        var previous = AdjustmentVector()
        for step in 0...100 {
            settings.waterColor = Double(step); settings.colorRecovery = Double(step)
            settings.light = Double(step); settings.visibility = Double(step)
            let vector = EasyMapping.evaluate(settings, observations: observations)
            for parameter in Parameter.allCases {
                XCTAssertTrue(parameter.limits.contains(vector[parameter]))
                XCTAssertLessThan(abs(vector[parameter] - previous[parameter]), 2)
            }
            previous = vector
        }
        settings.waterColor = .nan; settings.colorRecovery = .infinity
        settings.light = -.infinity; settings.visibility = .nan
        XCTAssertTrue(EasyMapping.evaluate(settings, observations: observations).isNeutral)
    }

    func testWaterEvidenceSurvivesBrightnessVariationButRejectsForeground() throws {
        let varying = try XCTUnwrap(scene { x, y in
            let scale = Float(x + y + 32) / 256
            return (0.015 * scale, 0.18 * scale, 0.3 * scale)
        })
        XCTAssertGreaterThan(varying.water?.confidence ?? 0, 0.4)
        XCTAssertGreaterThan(varying.water?.hueConsistency ?? 0, 0.99)
        let foreground = try XCTUnwrap(scene { x, y in
            if x < 32 || x > 160 || y < 24 || y > 104 { return (0.3, 0.3, 0.3) }
            return (0.03, 0.3, 0.1)
        })
        XCTAssertEqual(foreground.water?.boundarySupport, 0)
        XCTAssertEqual(foreground.water?.confidence, 0)
    }

    func testEasyNeutralityContinuityAndDeltas() throws {
        var recipe = EditRecipe(sourcePath: "/test", kind: .photo, mappingVersion: 3)
        var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                     chromaSigma: 0, luminanceSigma: 0, confidence: 1, validTiles: 12, frameCount: 1)
        analysis.scene = scene { _, _ in (0.03, 0.12, 0.32) }
        recipe.noiseAnalysis = analysis
        let observations = SourceObservations(recipe: recipe)
        XCTAssertTrue(WaterColorCalibration.evaluate(0, observations: observations).isNeutral)
        XCTAssertTrue(WaterColorCalibration.evaluate(.nan, observations: observations).isNeutral)
        XCTAssertEqual(WaterColorCalibration.evaluate(.greatestFiniteMagnitude, observations: observations),
                       WaterColorCalibration.evaluate(100, observations: observations))
        var previous = WaterColorCalibration.evaluate(-100, observations: observations)
        for coordinate in -99...100 {
            let vector = WaterColorCalibration.evaluate(Double(coordinate), observations: observations)
            for parameter in Parameter.allCases {
                XCTAssertTrue(vector[parameter].isFinite)
                XCTAssertLessThan(abs(vector[parameter] - previous[parameter]), 1.2)
            }
            if coordinate < 0 { XCTAssertEqual(vector[.aquaHue], 0); XCTAssertEqual(vector[.greenHue], 0) }
            previous = vector
        }
        recipe.color.setEffective(.aquaHue, to: 5)
        recipe.color.setEasy({ $0.waterColor = 60 }, observations: observations)
        XCTAssertEqual(recipe.color.manualDelta[.aquaHue], 5)
        XCTAssertEqual(recipe.color.effective[.aquaHue], recipe.color.base[.aquaHue] + 5)
        let water = recipe.color.waterColorContribution
        recipe.color.setEasy { $0.colorRecovery = 40; $0.light = 20; $0.visibility = 30 }
        XCTAssertEqual(recipe.color.waterColorContribution, water)
        var others = recipe.color.easy; others.waterColor = 0
        XCTAssertEqual(recipe.color.base, EasyMapping.evaluate(others).adding(try XCTUnwrap(water)))
        let restored = try JSONDecoder().decode(EditRecipe.self, from: JSONEncoder().encode(recipe))
        XCTAssertEqual(restored.color, recipe.color)
        XCTAssertTrue(restored.hasSupportedVersions)
        recipe.color.resetEasy()
        XCTAssertNil(recipe.color.waterColorContribution)
        XCTAssertEqual(recipe.color.effective[.aquaHue], 5)
        var softened = EditRecipe(sourcePath: "/blue", kind: .photo, mappingVersion: 3)
        softened.color.setEasy { $0.waterColor = -100 }
        let blueColor = try XCTUnwrap(CIColor(red: 0.02, green: 0.12, blue: 0.35, colorSpace: linearSpace))
        let blueImage = CIImage(color: blueColor)
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let pixels = floatPixels(RenderPlan(recipe: softened).grade(blueImage))
        XCTAssertGreaterThan(pixels[2], pixels[1])
        XCTAssertGreaterThan(pixels[1], pixels[0])
        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        XCTAssertTrue(recipe.hasSupportedVersions)
    }

    func testWaterProfilesConfidenceAndFallback() throws {
        var recipe = EditRecipe(sourcePath: "/test", kind: .photo)
        var last: AdjustmentVector?
        for step in 0...100 {
            let t = Float(step) / 100
            var analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                         chromaSigma: 0, luminanceSigma: 0, confidence: 1, validTiles: 12, frameCount: 1)
            analysis.scene = scene { _, _ in (0.03, 0.12 + 0.18 * t, 0.32 - 0.25 * t) }
            recipe.noiseAnalysis = analysis
            let vector = WaterColorCalibration.evaluate(60, observations: SourceObservations(recipe: recipe))
            if let last { XCTAssertLessThan(abs(vector[.aquaHue] - last[.aquaHue]), 1) }
            last = vector
            var easy = EasySettings(); easy.waterColor = 60
            XCTAssertEqual(EasyMapping.evaluate(easy, observations: SourceObservations(recipe: recipe)),
                           EasyMapping.evaluate(easy, observations: SourceObservations(recipe: recipe)))
        }
        let original = recipe.color
        var legacyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        legacyJSON.removeValue(forKey: "waterColorContribution")
        let legacy = try JSONDecoder().decode(ColorState.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
        XCTAssertEqual(legacy, original)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(recipe.noiseAnalysis)) as? [String: Any])
        var sceneJSON = try XCTUnwrap(payload["scene"] as? [String: Any])
        var waterJSON = try XCTUnwrap(sceneJSON["water"] as? [String: Any])
        last = nil
        for step in 0...100 {
            waterJSON["confidence"] = Double(step) / 100
            sceneJSON["water"] = waterJSON; payload["scene"] = sceneJSON
            recipe.noiseAnalysis = try JSONDecoder().decode(NoiseAnalysis.self, from: JSONSerialization.data(withJSONObject: payload))
            let vector = WaterColorCalibration.evaluate(60, observations: SourceObservations(recipe: recipe))
            if let last { XCTAssertLessThan(abs(vector[.greenHue] - last[.greenHue]), 1) }
            last = vector
        }
        recipe.sourcePath = "/other"
        XCTAssertEqual(WaterColorCalibration.evaluate(60, observations: SourceObservations(recipe: recipe)),
                       WaterColorCalibration.evaluate(60, observations: nil))
    }

    private func scene(_ color: (Int, Int) -> (Float, Float, Float)) -> SceneAnalysis? {
        let width = 192, height = 128
        var pixels = [Float](repeating: 1, count: width * height * 4)
        for y in 0..<height { for x in 0..<width {
            let rgb = color(x, y), i = (y * width + x) * 4
            pixels[i] = rgb.0; pixels[i + 1] = rgb.1; pixels[i + 2] = rgb.2
        } }
        return SceneEstimator.frame(pixels, width: width, height: height)
    }

    func testSceneObservationsAndConservativeFallbacks() throws {
        let blue = try XCTUnwrap(scene { _, _ in (0.03, 0.12, 0.32) })
        XCTAssertGreaterThan(try XCTUnwrap(blue.water).blue, 0.6)
        XCTAssertGreaterThan(blue.water!.confidence, 0.5)
        XCTAssertNotNil(scene { _, _ in (-0.005, 0.12, 0.32) }?.water)
        let aqua = try XCTUnwrap(scene { _, _ in (0.03, 0.3, 0.3) })
        XCTAssertEqual(aqua.water?.aqua, 1)
        let green = try XCTUnwrap(scene { _, _ in (0.03, 0.3, 0.07) })
        XCTAssertGreaterThan(green.water!.green, 0.8)
        XCTAssertLessThan(green.water!.confidence, 0.4) // Green foreground cannot be certified as water.
        let gray = try XCTUnwrap(scene { _, _ in (0.3, 0.3, 0.3) })
        XCTAssertNil(gray.water)
        XCTAssertEqual(gray.tone.p50, 0.3, accuracy: 0.001)
        let dark = try XCTUnwrap(scene { _, _ in (0.0005, 0.001, 0.003) })
        XCTAssertGreaterThan(dark.warm.redDeficiency, 0.7)
        XCTAssertEqual(dark.warm.usableRedFraction, 0)
        XCTAssertEqual(dark.warm.confidence, 0)
        XCTAssertEqual(dark.tone.shadowFraction, 1)
        let warm = try XCTUnwrap(scene { _, _ in (0.5, 0.25, 0.1) })
        XCTAssertEqual(warm.warm.warmPixelFraction, 1)
        XCTAssertEqual(warm.warm.redDeficiency, 0)
        let clipped = try XCTUnwrap(scene { _, _ in (1.2, 1, 1) })
        XCTAssertEqual(clipped.tone.highlightRiskFraction, 1)
        XCTAssertNil(clipped.water)
        let texture = try XCTUnwrap(scene { x, _ in x % 2 == 0 ? (0.03, 0.12, 0.32) : (0.6, 0.3, 0.1) })
        XCTAssertNil(texture.water)
        XCTAssertNil(SceneEstimator.frame([Float](repeating: 0, count: 32 * 32 * 4), width: 32, height: 32))
        XCTAssertEqual(scene { _, _ in (0.03, 0.12, 0.32) }, blue)
    }

    func testSceneHueContinuityAndRobustVideoAggregate() throws {
        var previous: SceneAnalysis.Water?
        for step in 0...60 {
            let hue = 120 + Double(step) * 2
            let color: (Float, Float, Float) = hue <= 180
                ? (0.03, 0.3, Float(0.03 + 0.27 * (hue - 120) / 60))
                : (0.03, Float(0.3 - 0.27 * (hue - 180) / 60), 0.3)
            let water = try XCTUnwrap(scene { _, _ in color }?.water)
            if let previous {
                XCTAssertLessThan(abs(water.blue - previous.blue), 0.04)
                XCTAssertLessThan(abs(water.green - previous.green), 0.04)
            }
            previous = water
        }
        let blue = try XCTUnwrap(scene { _, _ in (0.03, 0.12, 0.32) })
        let outlier = try XCTUnwrap(scene { _, _ in (1, 1, 1) })
        let recipe = EditRecipe(sourcePath: "/test", kind: .video)
        let noise = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                  chromaSigma: 0.01, luminanceSigma: 0.01, confidence: 1, validTiles: 12, frameCount: 3)
        let result = try XCTUnwrap(SceneEstimator.summarize([blue, outlier, blue], noise: noise))
        XCTAssertEqual(result.tone.p50, blue.tone.p50)
        XCTAssertEqual(try XCTUnwrap(result.water).blue, blue.water!.blue, accuracy: 1e-12)
        XCTAssertLessThan(result.water!.confidence, blue.water!.confidence)
        XCTAssertEqual(result, SceneEstimator.summarize([outlier, blue, blue], noise: noise))
        XCTAssertEqual(result.frameCount, 3)
    }

    func testScenePersistenceVersionAndUnchangedGrade() throws {
        var recipe = EditRecipe(sourcePath: "/test", kind: .photo)
        recipe.color.setEasy { $0.waterColor = 50; $0.colorRecovery = 40 }
        recipe.noiseAnalysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
                                            chromaSigma: 0.01, luminanceSigma: 0.01, confidence: 1, validTiles: 12, frameCount: 1)
        let source = noisyEdgeImage()
        let before = floatPixels(RenderPlan(recipe: recipe).grade(source))
        XCTAssertNil(SourceObservations(recipe: recipe).scene)
        recipe.noiseAnalysis?.scene = scene { _, _ in (0.03, 0.12, 0.32) }
        XCTAssertEqual(floatPixels(RenderPlan(recipe: recipe).grade(source)), before)
        let restored = try JSONDecoder().decode(EditRecipe.self, from: JSONEncoder().encode(recipe))
        XCTAssertEqual(SourceObservations(recipe: restored).scene, recipe.noiseAnalysis?.scene)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(recipe)) as? [String: Any])
        var analysis = try XCTUnwrap(json["noiseAnalysis"] as? [String: Any])
        analysis["scene"] = ["version": 999, "futureObservation": true]
        json["noiseAnalysis"] = analysis
        let unknown = try JSONDecoder().decode(EditRecipe.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(SourceObservations(recipe: unknown).scene)
        XCTAssertEqual(unknown.noiseAnalysis?.water, recipe.noiseAnalysis?.water)
        recipe.noiseAnalysis?.scene?.version = 999
        XCTAssertNil(SourceObservations(recipe: recipe).scene)
        recipe.noiseAnalysis?.scene?.version = 2
        recipe.sourcePath = "/other"
        XCTAssertNil(SourceObservations(recipe: recipe).scene)
    }

    func testSourceObservationsPreserveInterpretationAndLegacyJSON() throws {
        let legacy = Data(#"{"sourceBitDepth":10,"dynamicRange":"sdr","transfer":"ITU_R_709_2","evidence":"CoreMedia format description"}"#.utf8)
        let descriptor = try JSONDecoder().decode(SourceColorDescriptor.self, from: legacy)
        XCTAssertNil(descriptor.metadata)
        var recipe = EditRecipe(sourcePath: "/unknown/GX011247.MP4", kind: .video)
        recipe.sourceColor = descriptor
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 123, modificationTime: 456)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.01, luminanceSigma: 0.005,
                                             confidence: 0, validTiles: 0, frameCount: 3)
        recipe.sourceColor?.metadata = SourceMetadata(origin: .coreMediaFormatDescription, format: "hvc1",
                                                      pixelWidth: 5312, pixelHeight: 2988)
        XCTAssertEqual(NoiseAnalysisIdentity(recipe: recipe, fileSize: 123, modificationTime: 456), identity)
        let snapshot = SourceObservations(recipe: recipe)
        var history = EditHistory(recipe)
        var enriched = try XCTUnwrap(recipe.sourceColor)
        enriched.metadata?.cameraMake = "Another tagged value"
        history.setSourceColor(enriched)
        XCTAssertEqual(history.current.noiseAnalysis, snapshot.analysis)
        enriched.transfer = "HLG"
        history.setSourceColor(enriched)
        XCTAssertNil(history.current.noiseAnalysis)
        XCTAssertEqual(snapshot.analysis?.confidence, 0)
        XCTAssertNil(snapshot.analysis?.analysisBitmapBitsPerComponent)
        XCTAssertNil(snapshot.source?.metadata?.cameraModel)
        XCTAssertEqual(snapshot.source?.sourceBitDepth, 10)
        let restored = try JSONDecoder().decode(EditRecipe.self, from: JSONEncoder().encode(recipe))
        XCTAssertEqual(restored.sourceColor, recipe.sourceColor)
        XCTAssertEqual(SourceObservations(recipe: restored).analysis, snapshot.analysis)
        recipe.videoTrim.startSeconds = 1
        XCTAssertNil(SourceObservations(recipe: recipe).analysis)
        recipe.videoTrim.startSeconds = 0
        recipe.sourceColor?.transfer = "HLG"
        XCTAssertNil(SourceObservations(recipe: recipe).analysis)
        recipe.sourceColor = descriptor
        recipe.sourcePath = "/different.mp4"
        XCTAssertNil(SourceObservations(recipe: recipe).analysis)
        XCTAssertEqual(snapshot.source?.metadata?.format, "hvc1")
        XCTAssertNil(SourceObservations(recipe: EditRecipe(sourcePath: "/unknown", kind: .photo)).analysis)
    }

    func testSourceEvidenceDoesNotChangeRenderedPixels() throws {
        var recipe = EditRecipe(sourcePath: "/test", kind: .photo)
        recipe.color.setEasy { $0.waterColor = 50; $0.colorRecovery = 40 }
        let image = CIImage(color: CIColor(red: 0.1, green: 0.3, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let before = floatPixels(RenderPlan(recipe: recipe).grade(image))
        recipe.sourceColor = SourceColorDescriptor(sourceBitDepth: 10, dynamicRange: .sdr, evidence: "tagged",
                                                   metadata: SourceMetadata(origin: .imageIO, cameraMake: "Test", iso: 800))
        XCTAssertEqual(floatPixels(RenderPlan(recipe: recipe).grade(image)), before)
    }

    private let linearSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

    private func floatPixels(_ image: CIImage) -> [Float] {
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var pixels = [Float](repeating: 0, count: width * height * 4)
        let context = CIContext(options: [.workingColorSpace: linearSpace, .workingFormat: CIFormat.RGBAh])
        pixels.withUnsafeMutableBytes { bytes in
            context.render(image, toBitmap: bytes.baseAddress!, rowBytes: width * 16,
                           bounds: image.extent, format: .RGBAf, colorSpace: linearSpace)
        }
        return pixels
    }

    private func noisyEdgeImage() -> CIImage {
        let width = 128, height = 64
        var pixels = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let base: (Float, Float, Float) = x < 64 ? (0.2, 0.2, 0.2) : (0.36, 0.115, 0.30)
                let seed = (x * 7919 + y * 104729) % 1009
                let colorNoise = (Float(seed) / 1009 - 0.5) * 0.045
                let lumaNoise = (Float((seed * 73) % 1009) / 1009 - 0.5) * 0.018
                let offset = (y * width + x) * 4
                pixels[offset] = base.0 + colorNoise + lumaNoise
                pixels[offset + 1] = base.1 - colorNoise * 0.30 + lumaNoise
                pixels[offset + 2] = base.2 - colorNoise + lumaNoise
                pixels[offset + 3] = 1
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        return CIImage(bitmapData: data, bytesPerRow: width * 16,
                       size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: linearSpace)
    }

    func testV6SharpeningVersioningPersistenceAndOutputScale() throws {
        let source = noisyEdgeImage()
        var recipe = EditRecipe(sourcePath: "/tmp/detail.png", kind: .photo)
        XCTAssertTrue(RenderPlan(recipe: recipe).applyOutputFrame(source) === source)
        recipe.detail.sharpening = 80
        let sharpened = floatPixels(RenderPlan(recipe: recipe).applyOutputFrame(source))
        let original = floatPixels(source)
        let edge = (32 * 128 + 63) * 4
        XCTAssertTrue(sharpened.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(abs(sharpened[edge] - original[edge]), 0.0001)
        XCTAssertLessThan(abs(sharpened[edge] - original[edge]), 0.02)
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.01, luminanceSigma: 0.012,
                                            confidence: 1, validTiles: 12, frameCount: 1)
        let protected = floatPixels(RenderPlan(recipe: recipe).applyOutputFrame(source))
        let flat = (24 * 128 + 24) * 4
        XCTAssertLessThan(abs(protected[flat] - original[flat]), 0.002)
        recipe.outputFrame = OutputFrame(width: 64, height: 32, mode: .fit)
        XCTAssertEqual(RenderPlan(recipe: recipe).applyOutputFrame(source).extent.size,
                       CGSize(width: 64, height: 32))
        var history = EditHistory(recipe)
        history.apply { $0.detail.sharpening = 40 }
        history.undo()
        XCTAssertEqual(history.current.detail.sharpening, 80)
        history.redo()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        try store.save(history)
        XCTAssertEqual(try store.load(id: recipe.id).current.detail.sharpening, 40)

        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        recipe.outputFrame = nil
        XCTAssertTrue(RenderPlan(recipe: recipe).applyOutputFrame(source) === source)
        var oldObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(recipe)) as? [String: Any])
        var oldDetail = try XCTUnwrap(oldObject["technicalDetail"] as? [String: Any])
        oldDetail.removeValue(forKey: "sharpening")
        oldObject["technicalDetail"] = oldDetail
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: JSONSerialization.data(withJSONObject: oldObject))
        XCTAssertEqual(decoded.detail.sharpening, 0)
        XCTAssertTrue(RenderPlan(recipe: decoded).applyOutputFrame(source) === source)
    }

    func testV6DitherIsDeterministicBoundedAndZeroMean() {
        let source = CIImage(color: CIColor(red: 0.214, green: 0.214, blue: 0.214))
            .cropped(to: CGRect(x: 0, y: 0, width: 256, height: 128))
        let first = floatPixels(CoreRenderer.ditherV6(source, bits: 8, video: false))
        let second = floatPixels(CoreRenderer.ditherV6(source, bits: 8, video: false))
        let baseline = floatPixels(source)
        XCTAssertEqual(first, second)
        let videoA = floatPixels(CoreRenderer.ditherV6(source, bits: 10, video: true, frameIndex: 17))
        let videoB = floatPixels(CoreRenderer.ditherV6(source, bits: 10, video: true, frameIndex: 18))
        XCTAssertEqual(videoA, floatPixels(CoreRenderer.ditherV6(source, bits: 10, video: true, frameIndex: 17)))
        XCTAssertNotEqual(videoA, videoB)
        var sum = 0.0, maxChange = 0.0
        for index in stride(from: 0, to: first.count, by: 4) {
            let change = Double(first[index] - baseline[index])
            sum += change
            maxChange = max(maxChange, abs(change))
        }
        let mean = sum / Double(first.count / 4)
        print("CP6_DITHER mean_linear=\(mean) max_linear=\(maxChange)")
        XCTAssertLessThan(abs(mean), 0.00005)
        XCTAssertLessThan(maxChange, 0.005)
        XCTAssertGreaterThan(maxChange, 0.0001)
        let maxVideoChange = stride(from: 0, to: videoA.count, by: 4)
            .map { abs(Double(videoA[$0] - baseline[$0])) }.max() ?? 0
        XCTAssertLessThan(maxVideoChange, maxChange)
        XCTAssertTrue(first.allSatisfy(\.isFinite))
    }

    func testVisibilityDeltasPersistenceAndCurrentMapping() throws {
        var recipe = EditRecipe(sourcePath: "/tmp/water.jpg", kind: .photo)
        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        recipe.color.setEasy { $0.visibility = 50 }
        let initial = recipe.color.base
        XCTAssertGreaterThan(initial[.contrast], 4)
        XCTAssertGreaterThan(initial[.clarity], 8)
        XCTAssertEqual(initial[.dehaze], 0) // No source evidence for Easy Dehaze.
        recipe.color.setEffective(.clarity, to: 25)
        recipe.color.setEffective(.dehaze, to: 30)
        XCTAssertEqual(recipe.color.manualDelta[.clarity], 25 - initial[.clarity])
        XCTAssertEqual(recipe.color.manualDelta[.dehaze], 30)
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 100, modificationTime: 10)
        let water = WaterAnalysis(red: 0.05, green: 0.2, blue: 0.3,
                                  confidence: 0.75, samples: 80, frameCount: 1)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.003,
                                            luminanceSigma: 0.002, confidence: 0.8,
                                            validTiles: 10, frameCount: 1, water: water)
        var history = EditHistory(recipe)
        history.apply { $0.color.setEasy { $0.visibility = 100 } }
        var full = EasySettings(); full.visibility = 100
        XCTAssertEqual(history.current.color.effective[.clarity], EasyMapping.evaluate(full)[.clarity] + 25 - initial[.clarity], accuracy: 0.000001)
        XCTAssertEqual(history.current.color.effective[.dehaze], 30)
        history.undo()
        XCTAssertEqual(history.current.color.effective[.clarity], 25)
        history.redo()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        try store.save(history)
        let reopened = try store.load(id: recipe.id).current
        XCTAssertEqual(reopened.color, history.current.color)
        XCTAssertEqual(reopened.color.underwaterMappingVersion, 3)
        XCTAssertEqual(reopened.noiseAnalysis?.water, water)
        XCTAssertEqual(reopened.noiseAnalysis?.identity.version, 3)
        var current = ColorState(mappingVersion: 1)
        current.setEasy { $0.visibility = 100 }
        XCTAssertEqual(current.base, EasyMapping.evaluate(full))
    }

    func testV5NeutralBypassAndWaterEstimator() {
        let source = noisyEdgeImage()
        var recipe = EditRecipe(sourcePath: "/tmp/water.jpg", kind: .photo)
        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
        let water = WaterAnalysis(red: 0.12, green: 0.25, blue: 0.34,
                                  confidence: 1, samples: 200, frameCount: 1)
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0, luminanceSigma: 0,
                                            confidence: 1, validTiles: 10, frameCount: 1, water: water)
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
        var pixels = [Float](repeating: 0, count: 128 * 128 * 4)
        for y in 0..<128 {
            for x in 0..<128 {
                let index = (y * 128 + x) * 4
                pixels[index] = 0.12; pixels[index + 1] = 0.25
                pixels[index + 2] = 0.34; pixels[index + 3] = 1
            }
        }
        let estimate = WaterEstimator.frame(pixels, width: 128, height: 128)
        XCTAssertNotNil(estimate)
        XCTAssertEqual(estimate?.red ?? 0, 0.12, accuracy: 0.001)
        XCTAssertGreaterThan(estimate?.confidence ?? 0, 0.5)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = 0.9; pixels[index + 1] = 0.9; pixels[index + 2] = 0.9
        }
        XCTAssertNil(WaterEstimator.frame(pixels, width: 128, height: 128))
    }

    func testV5ClarityDehazeAndMaskAreBounded() {
        let width = 256, height = 128
        var pixels = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let plate: Float = (72..<112).contains(x) && (32..<96).contains(y) ? 0.07 : 0
                let grain = Float((x * 19 + y * 37) % 23) / 23000
                let offset = (y * width + x) * 4
                pixels[offset] = 0.10 + plate * 0.5 + grain
                pixels[offset + 1] = 0.24 + plate + grain
                pixels[offset + 2] = 0.34 + plate + grain
                pixels[offset + 3] = x < 8 ? 0 : 1
            }
        }
        let source = CIImage(bitmapData: pixels.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
                             size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: linearSpace)
        var recipe = EditRecipe(sourcePath: "/tmp/water.jpg", kind: .photo)
        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        let water = WaterAnalysis(red: 0.13, green: 0.28, blue: 0.38,
                                  confidence: 0.8, samples: 100, frameCount: 1)
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.002, luminanceSigma: 0.001,
                                            confidence: 1, validTiles: 12, frameCount: 1, water: water)
        recipe.color.setEffective(.clarity, to: 60)
        let clarity = floatPixels(RenderPlan(recipe: recipe).grade(source))
        let original = floatPixels(source)
        let edge = (64 * width + 72) * 4 + 1
        let interior = (64 * width + 90) * 4 + 1
        let outside = (64 * width + 65) * 4 + 1
        XCTAssertTrue(clarity.allSatisfy(\.isFinite))
        print("CP5_CLARITY edge=\(clarity[edge] - original[edge]) interior=\(clarity[interior] - original[interior]) outside=\(clarity[outside] - original[outside])")
        XCTAssertGreaterThan(abs(clarity[edge] - original[edge]), 0.0001)
        XCTAssertLessThan(clarity[edge] - original[edge], 0.02)
        XCTAssertLessThan(abs(clarity[interior] - original[interior]), 0.005)
        XCTAssertLessThan(abs(clarity[outside] - original[outside]), 0.01)
        recipe.color.setEffective(.clarity, to: -60)
        let softened = floatPixels(RenderPlan(recipe: recipe).grade(source))
        XCTAssertLessThan(softened[edge] - original[edge], -0.0001)
        recipe.color.setEffective(.clarity, to: 0)
        recipe.color.setEffective(.contrast, to: 30)
        let contrasted = floatPixels(RenderPlan(recipe: recipe).grade(source))
        XCTAssertGreaterThan(abs(contrasted[interior] - original[interior]),
                             abs(clarity[interior] - original[interior]) + 0.005)
        recipe.color.setEffective(.contrast, to: 0)
        recipe.color.setEffective(.dehaze, to: 50)
        let dehazed = floatPixels(RenderPlan(recipe: recipe).grade(source))
        XCTAssertTrue(dehazed.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(abs(dehazed[edge] - original[edge]), 0.0001)
        XCTAssertLessThan(abs(dehazed[edge] - original[edge]), 0.2)
        XCTAssertEqual(dehazed[(64 * width + 2) * 4 + 3], 0, accuracy: 0.001)
        recipe.color.setEffective(.dehaze, to: 0)
        var mask = EditMask(name: "Detail", kind: .radial)
        mask.center = NormalizedPoint(0.35, 0.5)
        mask.radiusX = 0.25; mask.radiusY = 0.4
        mask.adjustment[.clarity] = 60
        recipe.masks = [mask]
        let local = floatPixels(RenderPlan(recipe: recipe).grade(source))
        XCTAssertGreaterThan(abs(local[edge] - original[edge]), 0.0001)
        let far = (64 * width + 220) * 4 + 1
        XCTAssertEqual(local[far], original[far], accuracy: 0.001)

        var gradientPixels = [Float](repeating: 0, count: 128 * 128 * 4)
        for y in 0..<128 {
            for x in 0..<128 {
                let position = (y * 128 + x) * 4
                let fraction = Float(x) / 127
                gradientPixels[position] = 0.03
                gradientPixels[position + 1] = 0.14 + 0.16 * fraction
                gradientPixels[position + 2] = 0.30 + 0.20 * fraction
                gradientPixels[position + 3] = 1
            }
        }
        let gradientImage = CIImage(bitmapData: gradientPixels.withUnsafeBytes { Data($0) }, bytesPerRow: 128 * 16,
                                    size: CGSize(width: 128, height: 128), format: .RGBAf, colorSpace: linearSpace)
        recipe.masks = []
        recipe.color.setEffective(.dehaze, to: 100)
        let gradientOutput = floatPixels(RenderPlan(recipe: recipe).grade(gradientImage))
        XCTAssertTrue(gradientOutput.allSatisfy { $0.isFinite && $0 >= -0.001 && $0 <= 1.001 })
        let row = 64 * 128 * 4
        XCTAssertLessThan(gradientOutput[row + 16 * 4 + 1], gradientOutput[row + 112 * 4 + 1])
        XCTAssertLessThan(gradientOutput[row + 16 * 4 + 2], gradientOutput[row + 112 * 4 + 2])
    }

    func testV4NeutralAndLegacyV3Bypass() {
        let source = noisyEdgeImage()
        var recipe = EditRecipe(sourcePath: "/tmp/noise.png", kind: .photo)
        recipe.schemaVersion = 4; recipe.rendererVersion = 4; recipe.color = ColorState()
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
        recipe.rendererVersion = 3
        recipe.detail.colorNoise = 100
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
        recipe.rendererVersion = 4
        recipe.detail.autoProtection = false
        recipe.detail.colorNoise = 0
        XCTAssertTrue(RenderPlan(recipe: recipe).grade(source) === source)
    }

    func testV4ManualNoiseReducesFlatChromaAndRetainsColorEdge() {
        let source = noisyEdgeImage()
        var recipe = EditRecipe(sourcePath: "/tmp/noise.png", kind: .photo)
        recipe.schemaVersion = 4; recipe.rendererVersion = 4; recipe.color = ColorState()
        recipe.detail.autoProtection = false
        recipe.detail.colorNoise = 80
        recipe.detail.luminanceNoise = 30
        let output = RenderPlan(recipe: recipe).grade(source)
        let before = floatPixels(source), after = floatPixels(output)
        func value(_ pixels: [Float], x: Int, y: Int) -> Double {
            let offset = (y * 128 + x) * 4
            return Double(pixels[offset] - pixels[offset + 2])
        }
        func deviation(_ pixels: [Float]) -> Double {
            let values = (12..<52).flatMap { y in (12..<52).map { x in value(pixels, x: x, y: y) } }
            let mean = values.reduce(0, +) / Double(values.count)
            return sqrt(values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count))
        }
        let reduction = 1 - deviation(after) / deviation(before)
        let leftBefore = (12..<52).map { value(before, x: 60, y: $0) }.reduce(0, +) / 40
        let rightBefore = (12..<52).map { value(before, x: 67, y: $0) }.reduce(0, +) / 40
        let leftAfter = (12..<52).map { value(after, x: 60, y: $0) }.reduce(0, +) / 40
        let rightAfter = (12..<52).map { value(after, x: 67, y: $0) }.reduce(0, +) / 40
        let edgeRetention = abs(rightAfter - leftAfter) / abs(rightBefore - leftBefore)
        print("CP4_SYNTH chroma_reduction=\(reduction) edge_retention=\(edgeRetention)")
        XCTAssertGreaterThan(reduction, 0.20)
        XCTAssertGreaterThan(edgeRetention, 0.90)
        XCTAssertEqual(floatPixels(output), floatPixels(RenderPlan(recipe: recipe).grade(source)))
    }

    func testV4AnalysisPersistenceUndoAndInvalidation() throws {
        var recipe = EditRecipe(sourcePath: "/tmp/source.mov", kind: .video)
        recipe.schemaVersion = 4; recipe.rendererVersion = 4; recipe.color = ColorState()
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 100, modificationTime: 10)
        let analysis = NoiseAnalysis(identity: identity, chromaSigma: 0.01, luminanceSigma: 0.005,
                                     confidence: 0.8, validTiles: 10, frameCount: 3)
        var history = EditHistory(recipe)
        history.setNoiseAnalysis(analysis)
        history.apply { $0.detail.colorNoise = 40 }
        history.undo()
        XCTAssertEqual(history.current.noiseAnalysis, analysis)
        history.redo()
        XCTAssertEqual(history.current.detail.colorNoise, 40)
        XCTAssertEqual(history.current.noiseAnalysis, analysis)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        try store.save(history)
        let loaded = try store.load(id: recipe.id)
        XCTAssertEqual(loaded.current.noiseAnalysis, analysis)
        XCTAssertEqual(loaded.current.detail.colorNoise, 40)
        recipe.videoTrim.startSeconds = 2
        XCTAssertFalse(identity.matches(recipe))
        XCTAssertNil(RenderPlan(recipe: recipe).noiseAnalysis)
    }

    func testProtectionDropsOnlyGloballyDominatedMaskDemand() {
        let source = noisyEdgeImage()
        let recipe = EditRecipe(sourcePath: "/tmp/noise.png", kind: .photo)
        let analysis = NoiseAnalysis(identity: NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1),
            chromaSigma: 0.015, luminanceSigma: 0.015, confidence: 1, validTiles: 12, frameCount: 1)
        var left = EditMask(name: "Left", kind: .radial)
        left.center = NormalizedPoint(0.25, 0.5); left.radiusX = 0.22; left.radiusY = 0.45
        left.adjustment[.exposure] = 1.5
        var right = left; right.id = UUID(); right.center.x = 0.8; right.adjustment[.exposure] = 0.8
        var inverse = left; inverse.id = UUID(); inverse.inverted = true
        var brush = EditMask(name: "Brush", kind: .brush)
        brush.adjustment[.exposure] = 1
        brush.strokes = [BrushStroke(operation: .add, points: [NormalizedPoint(0.5, 0.5)], size: 0.4, feather: 0.5)]
        var detail = TechnicalDetail(); detail.colorNoise = 60; detail.luminanceNoise = 25
        func protect(_ masks: [EditMask], _ settings: TechnicalDetail) -> [Float] {
            floatPixels(CoreRenderer.protectV4(source, color: ColorState(), masks: masks,
                detail: settings, analysis: analysis, includeVisibilityStress: true))
        }
        // Manual global strengths exceed the maximum Auto contribution in both channels.
        XCTAssertTrue(protect([left, right, inverse, brush], detail) == protect([], detail))
        // Color can be dominated while luminance still needs a source-aligned local field.
        detail.luminanceNoise = 0
        let global = protect([], detail), local = protect([left], detail)
        let outside = (32 * 128 + 112) * 4
        var insideDifference: Float = 0
        for y in 8..<56 { for x in 16..<48 {
            let index = (y * 128 + x) * 4 + 1
            insideDifference = max(insideDifference, abs(local[index] - global[index]))
        }}
        XCTAssertGreaterThan(insideDifference, 0.0001)
        for c in 0..<4 { XCTAssertEqual(local[outside+c], global[outside+c], accuracy: 0.001) }
        // A stronger first local demand cannot dominate a weaker disjoint second mask.
        detail.colorNoise = 0
        let first = protect([left], detail), both = protect([left, right], detail)
        let rightPixel = (32 * 128 + 102) * 4
        XCTAssertGreaterThan(abs(both[rightPixel] - first[rightPixel]), 0.00001)
    }

    func testLocalClarityComposesAfterGlobalColorWithOrderedMasks() {
        let source = noisyEdgeImage()
        var color = ColorState(); color.setEffective(.exposure, to: 1); color.setEffective(.saturation, to: 50)
        var detail = TechnicalDetail(); detail.autoProtection = false
        var radial = EditMask(name: "Detail", kind: .radial)
        radial.adjustment[.clarity] = 80; radial.center.x = 0.25
        var inverse = radial.invertedCopy(); inverse.adjustment[.clarity] = -60
        var linear = EditMask(name: "Tone", kind: .linear); linear.adjustment[.exposure] = 0.4
        let colored = CoreRenderer.renderV3(source, color: color, masks: [])
        for masks in [[radial], [radial, inverse, linear], [linear, inverse, radial]] {
            let combined = CoreRenderer.renderV5(source, color: color, masks: masks, detail: detail, analysis: nil)
            // A neutral outer grade cannot assume its supplied source is bounded. It retains
            // explicit guide clamps, providing an equivalent source-pregraded reference.
            let reference = CoreRenderer.renderV5(colored, color: ColorState(), masks: masks, detail: detail, analysis: nil)
            let actual = floatPixels(combined), expected = floatPixels(reference)
            XCTAssertTrue(actual.allSatisfy(\.isFinite))
            XCTAssertTrue(actual == expected, "Global/local composition changed ordered-mask pixels")
        }
    }

    func testV4AutoUsesEffectiveGradeAndKeepsMaskProtectionLocal() {
        let source = noisyEdgeImage()
        var recipe = EditRecipe(sourcePath: "/tmp/noise.png", kind: .photo)
        recipe.schemaVersion = 4; recipe.rendererVersion = 4; recipe.color = ColorState()
        let identity = NoiseAnalysisIdentity(recipe: recipe, fileSize: 1, modificationTime: 1)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.015, luminanceSigma: 0.012,
                                            confidence: 1, validTiles: 12, frameCount: 1)
        var mask = EditMask(name: "Local lift", kind: .radial)
        mask.center = NormalizedPoint(0.25, 0.5)
        mask.radiusX = 0.25
        mask.radiusY = 0.45
        mask.adjustment[.exposure] = 1
        recipe.masks = [mask]
        let protected = CoreRenderer.protectV4(source, color: recipe.color, masks: recipe.masks,
                                               detail: recipe.detail, analysis: recipe.noiseAnalysis)
        let before = floatPixels(source), after = floatPixels(protected)
        let inside = (32 * 128 + 32) * 4
        let outside = (32 * 128 + 112) * 4
        XCTAssertGreaterThan((0..<3).reduce(0.0) { $0 + abs(Double(after[inside + $1] - before[inside + $1])) }, 0.0001)
        // The active CI kernel writes half-float output, so outside-mask pixels can round once.
        for channel in 0..<4 { XCTAssertEqual(after[outside + channel], before[outside + channel], accuracy: 0.001) }
        recipe.detail.autoProtection = false
        XCTAssertTrue(CoreRenderer.protectV4(source, color: recipe.color, masks: recipe.masks,
                                             detail: recipe.detail, analysis: recipe.noiseAnalysis) === source)
        var easy = ColorState()
        easy.setEasy { $0.light = 50 }
        var manual = ColorState()
        for parameter in Parameter.allCases {
            manual.setEffective(parameter, to: easy.effective[parameter])
        }
        let a = NoiseProtection.demand(adjustment: easy.effective, detail: TechnicalDetail(), analysis: recipe.noiseAnalysis)
        let b = NoiseProtection.demand(adjustment: manual.effective, detail: TechnicalDetail(), analysis: recipe.noiseAnalysis)
        XCTAssertEqual(a.color, b.color)
        XCTAssertEqual(a.luminance, b.luminance)
    }

    private func v3Pixel(_ rgb: (Float, Float, Float), adjustments: [(Parameter, Double)], alpha: Float = 1) throws -> [Float] {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let sourceValues: [Float] = [rgb.0 * alpha, rgb.1 * alpha, rgb.2 * alpha, alpha]
        let data = sourceValues.withUnsafeBytes { Data($0) }
        let source = CIImage(bitmapData: data, bytesPerRow: 16, size: CGSize(width: 1, height: 1),
                             format: .RGBAf, colorSpace: space)
        var recipe = EditRecipe(sourcePath: "/tmp/swatch.png", kind: .photo)
        for (parameter, value) in adjustments { recipe.color.setEffective(parameter, to: value) }
        let result = RenderPlan(recipe: recipe).grade(source)
        let context = CIContext(options: [.workingColorSpace: space, .workingFormat: CIFormat.RGBAh])
        var pixels = [Float](repeating: 0, count: 4)
        pixels.withUnsafeMutableBytes { bytes in
            context.render(result, toBitmap: bytes.baseAddress!, rowBytes: 16,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: space)
        }
        return pixels
    }

    func testV3ExposureWhiteBalanceAndNeutral() throws {
        let neutral = try v3Pixel((0.1, 0.2, 0.3), adjustments: [])
        XCTAssertEqual(neutral[0], 0.1, accuracy: 0.001)
        XCTAssertEqual(neutral[1], 0.2, accuracy: 0.001)
        XCTAssertEqual(neutral[2], 0.3, accuracy: 0.001)
        let doubled = try v3Pixel((0.1, 0.2, 0.3), adjustments: [(.exposure, 1)])
        for channel in 0..<3 { XCTAssertEqual(doubled[channel], neutral[channel] * 2, accuracy: 0.005) }
        let warm = try v3Pixel((0.2, 0.2, 0.2), adjustments: [(.temperature, 50)])
        XCTAssertGreaterThan(warm[0], warm[2])
        let magenta = try v3Pixel((0.2, 0.2, 0.2), adjustments: [(.tint, 50)])
        XCTAssertGreaterThan((magenta[0] + magenta[2]) / 2, magenta[1])
    }

    func testV3ToneProjectionAndFiniteExtendedValues() throws {
        var vector = AdjustmentVector()
        vector[.contrast] = -100
        vector[.shadows] = 100
        vector[.highlights] = -100
        vector[.blacks] = 100
        vector[.whites] = -100
        let samples = ToneCurveV3.samples(for: vector)
        XCTAssertEqual(samples.count, 4096)
        let minimumStep = Float(0.05 * 24 / 4095)
        for index in 1..<samples.count {
            XCTAssertTrue(samples[index].isFinite)
            XCTAssertGreaterThanOrEqual(samples[index] - samples[index - 1], minimumStep - 0.00001)
        }
        let extended = try v3Pixel((-0.2, 0.5, 1.4), adjustments: [(.contrast, 50), (.saturation, 50)])
        XCTAssertTrue(extended.allSatisfy(\.isFinite))
        XCTAssertTrue(extended.prefix(3).allSatisfy { (0...1).contains($0) })
    }

    func testV3ToneRenderingIsOrderedAndDirectional() throws {
        let settings: [(Parameter, Double)] = [(.contrast, -100), (.shadows, 100),
                                               (.highlights, -100), (.blacks, 100), (.whites, -100)]
        let grays: [Float] = [0.001, 0.003, 0.01, 0.03, 0.08, 0.18, 0.4, 0.7, 0.95]
        let output = try grays.map { try v3Pixel(($0, $0, $0), adjustments: settings)[0] }
        for index in 1..<output.count { XCTAssertGreaterThan(output[index], output[index - 1]) }
        let shadow = try v3Pixel((0.03, 0.03, 0.03), adjustments: [(.shadows, 50)])
        XCTAssertGreaterThan(shadow[0], 0.03)
        let highlight = try v3Pixel((0.7, 0.7, 0.7), adjustments: [(.highlights, -50)])
        XCTAssertLessThan(highlight[0], 0.7)
        let pivot = try v3Pixel((0.18, 0.18, 0.18), adjustments: [(.contrast, 70)])
        XCTAssertEqual(pivot[0], 0.18, accuracy: 0.002)
        let neutralBright = try v3Pixel((0.9, 0.9, 0.9), adjustments: [])
        let tinyExposure = try v3Pixel((0.9, 0.9, 0.9), adjustments: [(.exposure, 0.0001)])
        XCTAssertLessThan(abs(tinyExposure[0] - neutralBright[0]), 0.001)
    }

    func testV3MixerHueDirectionsGraysAndAlpha() throws {
        let green = try v3Pixel((0.02, 0.45, 0.08), adjustments: [])
        let shiftedGreen = try v3Pixel((0.02, 0.45, 0.08), adjustments: [(.greenHue, 80)])
        XCTAssertGreaterThan(shiftedGreen[2], green[2])
        let aqua = try v3Pixel((0.02, 0.35, 0.48), adjustments: [])
        let shiftedAqua = try v3Pixel((0.02, 0.35, 0.48), adjustments: [(.aquaHue, 80)])
        XCTAssertGreaterThan(shiftedAqua[2] - shiftedAqua[1], aqua[2] - aqua[1])
        let gray = try v3Pixel((0.3, 0.3, 0.3), adjustments: [(.redHue, 100), (.greenHue, 100)])
        XCTAssertEqual(gray[0], gray[1], accuracy: 0.002)
        XCTAssertEqual(gray[1], gray[2], accuracy: 0.002)
        let desaturated = try v3Pixel((0.02, 0.45, 0.08), adjustments: [(.saturation, -100)])
        XCTAssertEqual(desaturated[0], desaturated[1], accuracy: 0.002)
        XCTAssertEqual(desaturated[1], desaturated[2], accuracy: 0.002)
        let redLeft = try v3Pixel((0.5, 0.01, 0.02), adjustments: [(.redHue, 70)])
        let redRight = try v3Pixel((0.5, 0.02, 0.01), adjustments: [(.redHue, 70)])
        for channel in 0..<3 { XCTAssertLessThan(abs(redLeft[channel] - redRight[channel]), 0.06) }
        let transparent = try v3Pixel((0.2, 0.3, 0.4), adjustments: [(.vibrance, 100)], alpha: 0)
        XCTAssertTrue(transparent.allSatisfy(\.isFinite))
        XCTAssertEqual(transparent[3], 0, accuracy: 0.0001)
        let translucent = try v3Pixel((0.2, 0.3, 0.4), adjustments: [(.blueHue, 50)], alpha: 0.25)
        XCTAssertTrue(translucent.allSatisfy(\.isFinite))
        XCTAssertEqual(translucent[3], 0.25, accuracy: 0.001)
    }

    func testV3AllEightMixerBandsRespond() throws {
        let swatches: [((Float, Float, Float), Parameter, Parameter, Parameter)] = [
            ((0.5, 0.02, 0.02), .redHue, .redSaturation, .redLuminance),
            ((0.5, 0.2, 0.01), .orangeHue, .orangeSaturation, .orangeLuminance),
            ((0.5, 0.5, 0.01), .yellowHue, .yellowSaturation, .yellowLuminance),
            ((0.02, 0.5, 0.02), .greenHue, .greenSaturation, .greenLuminance),
            ((0.02, 0.4, 0.5), .aquaHue, .aquaSaturation, .aquaLuminance),
            ((0.01, 0.05, 0.5), .blueHue, .blueSaturation, .blueLuminance),
            ((0.2, 0.01, 0.5), .purpleHue, .purpleSaturation, .purpleLuminance),
            ((0.5, 0.01, 0.2), .magentaHue, .magentaSaturation, .magentaLuminance)
        ]
        for (swatch, hue, saturation, luminance) in swatches {
            let before = try v3Pixel(swatch, adjustments: [])
            for (parameter, value) in [(hue, 50.0), (saturation, -50.0), (luminance, 50.0)] {
                let after = try v3Pixel(swatch, adjustments: [(parameter, value)])
                let change = zip(before.prefix(3), after.prefix(3)).reduce(0 as Float) { $0 + abs($1.0 - $1.1) }
                XCTAssertGreaterThan(change, 0.003, "\(parameter) produced no visible change")
            }
        }
    }

    func testV3SaturationAndVibranceScaleChroma() throws {
        let source: (Float, Float, Float) = (0.24, 0.27, 0.3)
        let neutral = try v3Pixel(source, adjustments: [])
        let saturated = try v3Pixel(source, adjustments: [(.saturation, 60)])
        let vivid = try v3Pixel(source, adjustments: [(.vibrance, 60)])
        let muted = try v3Pixel(source, adjustments: [(.vibrance, -60)])
        func spread(_ pixel: [Float]) -> Float { pixel[2] - pixel[0] }
        XCTAssertGreaterThan(spread(saturated), spread(neutral))
        XCTAssertGreaterThan(spread(vivid), spread(neutral))
        XCTAssertLessThan(spread(muted), spread(neutral))
    }

    func testV3MaskedGradeKeepsGlobalAdjustment() {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let context = CIContext(options: [.workingColorSpace: space, .workingFormat: CIFormat.RGBAh])
        let source = CIImage(color: CIColor(red: 0.2, green: 0.3, blue: 0.4))
            .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        var recipe = EditRecipe(sourcePath: "/tmp/masked.png", kind: .photo)
        recipe.color.setEffective(.exposure, to: 0.4)
        let global = RenderPlan(recipe: recipe).grade(source)
        var mask = EditMask(name: "Center", kind: .radial)
        mask.adjustment[.exposure] = 0.5
        recipe.masks = [mask]
        let combined = RenderPlan(recipe: recipe).grade(source)
        func pixel(_ image: CIImage, x: Int, y: Int) -> Float {
            var values = [Float](repeating: 0, count: 4)
            values.withUnsafeMutableBytes { bytes in
                context.render(image, toBitmap: bytes.baseAddress!, rowBytes: 16,
                               bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBAf, colorSpace: space)
            }
            return values[0]
        }
        XCTAssertGreaterThan(pixel(combined, x: 8, y: 8), pixel(global, x: 8, y: 8))
        XCTAssertEqual(pixel(combined, x: 0, y: 0), pixel(global, x: 0, y: 0), accuracy: 0.002)
        XCTAssertGreaterThan(pixel(global, x: 0, y: 0), pixel(source, x: 0, y: 0))
    }

    func testSavedRendererColorReferences() throws {
        let contextV1 = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        let contextV2 = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, .workingFormat: CIFormat.RGBAh])
        var recipe = EditRecipe(sourcePath: "/tmp/color-reference.jpg", kind: .photo)
        recipe.color = ColorState()
        recipe.color.setEffective(.exposure, to: 0.5)
        recipe.color.setEffective(.temperature, to: 18)
        recipe.color.setEffective(.contrast, to: 24)
        recipe.color.setEffective(.greenHue, to: 42)
        recipe.color.setEffective(.aquaSaturation, to: 35)
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.18, 0.18), (0.06, 0.42, 0.11), (0.04, 0.35, 0.48)]
        let expected: [Int: [[UInt8]]] = [
            1: [[57, 60, 64, 255], [16, 157, 74, 255], [2, 149, 237, 255]],
            2: [[49, 49, 51, 255], [3, 120, 54, 255], [1, 98, 143, 255]],
            3: [[53, 51, 49, 255], [0, 125, 59, 255], [5, 103, 144, 255]],
            4: [[53, 51, 49, 255], [0, 125, 59, 255], [5, 103, 144, 255]]
        ]
        for version in [1, 2, 3, 4] {
            recipe.schemaVersion = version
            recipe.rendererVersion = version == 1 ? nil : version
            var savedObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(recipe)) as? [String: Any])
            savedObject.removeValue(forKey: "technicalDetail")
            savedObject.removeValue(forKey: "noiseAnalysis")
            let historical = try JSONDecoder().decode(EditRecipe.self, from: JSONSerialization.data(withJSONObject: savedObject))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = ProjectStore(directory: folder)
            try store.save(EditHistory(historical))
            let reopened = try store.load(id: recipe.id).current
            let context = version == 1 ? contextV1 : contextV2
            for (index, (red, green, blue)) in colors.enumerated() {
                let source = CIImage(color: CIColor(red: red, green: green, blue: blue)).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
                let rendered = RenderPlan(recipe: reopened).grade(source)
                let image = try XCTUnwrap(context.createCGImage(rendered, from: rendered.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
                let bytes = Array(try XCTUnwrap(image.dataProvider?.data) as Data)
                XCTAssertEqual(Array(bytes.prefix(4)), try XCTUnwrap(expected[version]?[index]),
                               "Saved renderer v\(version) color changed")
            }
        }
    }
    func testRendererVersionDefaultsAndLegacyDecode() throws {
        let current = EditRecipe(sourcePath: "/tmp/source.jpg", kind: .photo)
        XCTAssertEqual(current.schemaVersion, 6)
        XCTAssertEqual(current.rendererVersion, 6)
        XCTAssertEqual(current.color.underwaterMappingVersion, 3)
        var historical = current
        historical.color = ColorState()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(historical)) as? [String: Any])
        object.removeValue(forKey: "rendererVersion")
        object.removeValue(forKey: "sourceColor")
        object.removeValue(forKey: "technicalDetail")
        object.removeValue(forKey: "noiseAnalysis")
        object["schemaVersion"] = 1
        var legacy = try JSONDecoder().decode(EditRecipe.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(legacy.rendererVersion)
        XCTAssertEqual(RenderPlan(recipe: legacy).version, 1)
        XCTAssertEqual(legacy.color.underwaterMappingVersion, 3)
        legacy.color.setEasy { $0.visibility = 100 }
        var visibility = EasySettings(); visibility.visibility = 100
        XCTAssertEqual(legacy.color.effective, EasyMapping.evaluate(visibility))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        try store.save(EditHistory(legacy))
        let reopened = try store.load(id: legacy.id).current
        XCTAssertNil(reopened.rendererVersion)
        XCTAssertEqual(reopened.color.effective, legacy.color.effective)
        let source = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.8))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        let expected = CoreRenderer.render(source, color: reopened.color, masks: reopened.masks)
        let actual = RenderPlan(recipe: reopened).grade(source)
        let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        let a = try XCTUnwrap(context.createCGImage(expected, from: expected.extent))
        let b = try XCTUnwrap(context.createCGImage(actual, from: actual.extent))
        XCTAssertEqual(Array(try XCTUnwrap(a.dataProvider?.data) as Data), Array(try XCTUnwrap(b.dataProvider?.data) as Data))
    }
    func testV2NeutralPlanAndSourceColorAcrossUndoAndStorage() throws {
        let source = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.8))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        var transitional = EditRecipe(sourcePath: "/tmp/source.jpg", kind: .photo)
        transitional.schemaVersion = 2
        transitional.rendererVersion = 2
        transitional.color = ColorState()
        var history = EditHistory(transitional)
        XCTAssertTrue(RenderPlan(recipe: history.current).grade(source) === source)
        history.apply { $0.color.setEffective(.exposure, to: 0.5) }
        let descriptor = SourceColorDescriptor(sourceBitDepth: 10, primaries: "ITU_R_709_2", transfer: "ITU_R_709_2",
                                               fullRange: true, dynamicRange: .sdr, evidence: "fixture")
        history.setSourceColor(descriptor)
        history.undo()
        XCTAssertEqual(history.current.sourceColor, descriptor)
        history.redo()
        XCTAssertEqual(history.current.sourceColor, descriptor)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        try store.save(history)
        let reopened = try store.load(id: history.current.id)
        XCTAssertEqual(reopened.current.sourceColor, descriptor)
        XCTAssertEqual(reopened.current.rendererVersion, 2)
        XCTAssertEqual(reopened.current.color.manualDelta[.exposure], 0.5)
        var relinked = reopened
        relinked.apply { $0.sourcePath = "/tmp/relinked.jpg"; $0.sourceColor = nil }
        let replacement = SourceColorDescriptor(sourceBitDepth: 8, dynamicRange: .sdr, evidence: "relink")
        relinked.setSourceColor(replacement)
        relinked.undo()
        XCTAssertEqual(relinked.current.sourceColor, descriptor)
    }
    func testNeutralIdentity() {
        let source = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.8))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        let result = CoreRenderer.render(source, adjustment: AdjustmentVector())
        XCTAssertTrue(result === source)
    }

    func testGradeSerialization() throws {
        var adjustment = AdjustmentVector()
        adjustment[.exposure] = 0.5
        adjustment[.saturation] = 18
        XCTAssertEqual(try JSONDecoder().decode(AdjustmentVector.self, from: JSONEncoder().encode(adjustment)), adjustment)
    }

    func testEasyBaseManualDeltaAndRoundTrip() throws {
        var state = ColorState()
        state.setEasy { $0.waterColor = 50; $0.colorRecovery = 50 }
        let initial = state.base
        XCTAssertGreaterThan(initial[.redSaturation], 0)
        state.setEffective(.temperature, to: 15)
        let delta = 15 - initial[.temperature]
        XCTAssertEqual(state.manualDelta[.temperature], delta)
        state.setEasy { $0.waterColor = 100 }
        XCTAssertEqual(state.manualDelta[.temperature], delta)
        XCTAssertEqual(state.effective[.temperature], state.base[.temperature] + delta)
        XCTAssertEqual(state.effective[.redSaturation], initial[.redSaturation])
        let reopened = try JSONDecoder().decode(ColorState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(reopened, state)
        XCTAssertFalse(reopened.base.isNeutral)
    }

    func testWaterCurveAndHueDirection() {
        var state = ColorState()
        state.setEasy { $0.waterColor = -50 }
        XCTAssertEqual(state.base[.aquaHue], 0)
        XCTAssertEqual(state.base[.temperature], 0)
        state.setEasy { $0.waterColor = 25 }
        XCTAssertGreaterThan(state.base[.aquaHue], 0)
        var vector = AdjustmentVector()
        vector[.greenHue] = 100
        let shifted = ColorMath.applyLinearRGB(0, 0.5, 0, adjustment: vector)
        XCTAssertGreaterThan(shifted.2, 0.01)
        XCTAssertTrue(shifted.0.isFinite && shifted.1.isFinite && shifted.2.isFinite)
    }

    func testHistoryAndAtomicStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProjectStore(directory: directory)
        var history = EditHistory(EditRecipe(sourcePath: "/tmp/source.jpg", kind: .photo))
        history.apply { $0.color.setEasy { $0.waterColor = 50 } }
        let initialHue = history.current.color.effective[.aquaHue]
        history.apply { $0.color.setEffective(.aquaHue, to: 20) }
        history.undo()
        XCTAssertEqual(history.current.color.effective[.aquaHue], initialHue)
        history.redo()
        XCTAssertEqual(history.current.color.effective[.aquaHue], 20)
        history.undo()
        history.apply { $0.color.setEffective(.aquaHue, to: 23) }
        XCTAssertTrue(history.redoStack.isEmpty)
        try store.save(history)
        let reopened = try store.load(id: history.current.id)
        XCTAssertEqual(reopened.current.color.effective[.aquaHue], 23)
        XCTAssertEqual(reopened.undoStack.count, 2)
        XCTAssertEqual(try store.loadAll().count, 1)
    }

    func testExportStateAndCorruptSessionRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProjectStore(directory: directory)
        var history = EditHistory(EditRecipe(sourcePath: "/tmp/source.jpg", kind: .photo))
        XCTAssertFalse(history.current.hasUnexportedEdits)
        history.apply { $0.color.setEasy { $0.waterColor = 50 } }
        XCTAssertTrue(history.current.hasUnexportedEdits)
        history.markExported()
        XCTAssertFalse(history.current.hasUnexportedEdits)
        try store.save(history)
        let reopened = try store.load(id: history.current.id)
        XCTAssertFalse(reopened.current.hasUnexportedEdits)
        history.apply { $0.color.setEffective(.aquaHue, to: 20) }
        XCTAssertTrue(history.current.hasUnexportedEdits)
        history.undo()
        XCTAssertTrue(history.current.hasUnexportedEdits)
        let corrupt = directory.appendingPathComponent(UUID().uuidString + ".json")
        try Data("broken".utf8).write(to: corrupt)
        let recovered = try store.loadRecovering()
        XCTAssertEqual(recovered.histories.count, 1)
        XCTAssertEqual(recovered.failedFiles.map { $0.standardizedFileURL.path }, [corrupt.standardizedFileURL.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: corrupt.path))
    }

    func testCropGeometryAcrossOrientations() {
        var geometry = Geometry()
        geometry.aspect = .fourFive
        let portrait = geometry.cropRect(in: CGRect(x: 0, y: 0, width: 1536, height: 2048))
        XCTAssertEqual(portrait.width, 1536)
        XCTAssertEqual(portrait.height, 1920)
        geometry.aspect = .nineSixteen
        let landscape = geometry.cropRect(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertEqual(landscape.height, 1080)
        XCTAssertEqual(landscape.width, 607.5)
        geometry.centerX = 0
        XCTAssertEqual(geometry.cropRect(in: CGRect(x: 0, y: 0, width: 1920, height: 1080)).minX, 0)
    }

    func testEveryMathControlHasEffect() {
        let hues: [Double] = [0, 30, 60, 120, 180, 240, 275, 320]
        func linear(_ encoded: Double) -> Double {
            encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
        }
        for (index, parameter) in Parameter.allCases.prefix(34).enumerated() where parameter != .temperature && parameter != .tint {
            let sample: (Double, Double, Double)
            if index >= 10 {
                let hue = hues[(index - 10) / 3] / 60
                let x = 0.8 * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
                let encoded: (Double, Double, Double)
                switch hue {
                case ..<1: encoded = (0.9, 0.1 + x, 0.1)
                case ..<2: encoded = (0.1 + x, 0.9, 0.1)
                case ..<3: encoded = (0.1, 0.9, 0.1 + x)
                case ..<4: encoded = (0.1, 0.1 + x, 0.9)
                case ..<5: encoded = (0.1 + x, 0.1, 0.9)
                default: encoded = (0.9, 0.1, 0.1 + x)
                }
                sample = (linear(encoded.0), linear(encoded.1), linear(encoded.2))
            } else if parameter == .highlights || parameter == .whites { sample = (0.8, 0.7, 0.6) }
            else if parameter == .shadows || parameter == .blacks { sample = (0.2, 0.15, 0.1) }
            else { sample = (0.4, 0.2, 0.1) }
            var adjustment = AdjustmentVector()
            adjustment[parameter] = parameter == .exposure ? 0.5 : 30
            let changed = ColorMath.applyLinearRGB(sample.0, sample.1, sample.2, adjustment: adjustment)
            let difference = abs(changed.0 - sample.0) + abs(changed.1 - sample.1) + abs(changed.2 - sample.2)
            XCTAssertGreaterThan(difference, 0.0001, "\(parameter) did not change its test color")
        }
    }

    func testMaskMathBrushPersistenceAndLocalBlend() throws {
        var mask = EditMask(name: "Subject", kind: .brush)
        mask.strokes = [
            BrushStroke(operation: .add, points: [NormalizedPoint(0.5, 0.5)], size: 0.4, feather: 0.5),
            BrushStroke(operation: .erase, points: [NormalizedPoint(0.5, 0.5)], size: 0.1, feather: 0.5)
        ]
        XCTAssertEqual(MaskMath.alpha(at: NormalizedPoint(0.5, 0.5), mask: mask), 0, accuracy: 0.001)
        XCTAssertGreaterThan(MaskMath.alpha(at: NormalizedPoint(0.6, 0.5), mask: mask), 0.5)
        let restored = try JSONDecoder().decode(EditMask.self, from: JSONEncoder().encode(mask))
        XCTAssertEqual(restored, mask)
        var radial = EditMask(name: "Center", kind: .radial)
        radial.adjustment[.exposure] = 1
        let source = CIImage(color: CIColor(red: 0.2, green: 0.2, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        let rendered = CoreRenderer.render(source, color: ColorState(), masks: [radial])
        let context = CIContext()
        let cg = try XCTUnwrap(context.createCGImage(rendered, from: source.extent))
        let bitmap = NSBitmapImageRep(cgImage: cg)
        let center = try XCTUnwrap(bitmap.colorAt(x: 32, y: 32))
        let corner = try XCTUnwrap(bitmap.colorAt(x: 0, y: 0))
        XCTAssertGreaterThan(center.redComponent, corner.redComponent + 0.05)
        XCTAssertEqual(corner.redComponent, 0.2, accuracy: 0.03)
    }

    func testRotateAndStraightenGeometry() {
        var geometry = Geometry()
        geometry.rotateQuarterTurns = 1
        XCTAssertEqual(geometry.outputSize(for: CGSize(width: 100, height: 200)), CGSize(width: 200, height: 100))
        let source = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 200))
        let rotated = CoreRenderer.applyGeometry(source, geometry: geometry)
        XCTAssertEqual(rotated.extent.size.width, 200, accuracy: 0.001)
        XCTAssertEqual(rotated.extent.size.height, 100, accuracy: 0.001)
        geometry.rotateQuarterTurns = 0
        geometry.straightenDegrees = 10
        let straightened = CoreRenderer.applyGeometry(source, geometry: geometry)
        XCTAssertLessThan(straightened.extent.width, 100)
        XCTAssertLessThan(straightened.extent.height, 200)
        XCTAssertEqual(straightened.extent.width / straightened.extent.height, 0.5, accuracy: 0.001)
    }

    func testFreeCropAndLinearMaskInversion() {
        var geometry = Geometry()
        geometry.aspect = .free
        geometry.freeWidth = 0.5
        geometry.freeHeight = 0.75
        geometry.centerX = 1
        let crop = geometry.cropRect(in: CGRect(x: 0, y: 0, width: 1000, height: 800))
        XCTAssertEqual(crop, CGRect(x: 500, y: 100, width: 500, height: 600))
        var mask = EditMask(name: "Sky", kind: .linear)
        XCTAssertLessThan(MaskMath.alpha(at: NormalizedPoint(0.5, 0.1), mask: mask), 0.01)
        XCTAssertGreaterThan(MaskMath.alpha(at: NormalizedPoint(0.5, 0.9), mask: mask), 0.99)
        mask.inverted = true
        XCTAssertGreaterThan(MaskMath.alpha(at: NormalizedPoint(0.5, 0.1), mask: mask), 0.99)
    }

    func testSourcePointMappingSurvivesCropAndRotation() {
        let size = CGSize(width: 1536, height: 2048)
        for turn in [-1, 0, 1, 2] {
            var geometry = Geometry()
            geometry.aspect = .fourFive
            geometry.cropScale = 0.8
            geometry.centerX = 0.7
            geometry.centerY = 0.3
            geometry.straightenDegrees = 7
            geometry.rotateQuarterTurns = turn
            let source = NormalizedPoint(0.5, 0.5)
            let displayed = geometry.outputPoint(fromSourceNormalized: source, sourceSize: size)
            let restored = geometry.sourcePoint(fromOutputNormalized: displayed, sourceSize: size)
            XCTAssertEqual(restored.x, source.x, accuracy: 0.000001)
            XCTAssertEqual(restored.y, source.y, accuracy: 0.000001)
        }
    }

    func testIndependentInverseMaskAndRadialRotationRoundTrip() throws {
        var original = EditMask(name: "Foreground", kind: .brush)
        original.strokes = [BrushStroke(operation: .add, points: [NormalizedPoint(0.5, 0.5)], size: 0.4, feather: 0.2)]
        original.adjustment[.exposure] = 1
        let copy = original.invertedCopy()
        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertTrue(copy.adjustment.isNeutral)
        XCTAssertEqual(MaskMath.alpha(at: NormalizedPoint(0.5, 0.5), mask: copy), 1 - MaskMath.alpha(at: NormalizedPoint(0.5, 0.5), mask: original), accuracy: 0.001)
        original.strokes.removeAll()
        XCTAssertEqual(copy.strokes.count, 1)
        XCTAssertEqual(try JSONDecoder().decode(EditMask.self, from: JSONEncoder().encode(copy)), copy)

        var radial = EditMask(name: "Oval", kind: .radial)
        radial.radiusX = 0.4
        radial.radiusY = 0.1
        let point = NormalizedPoint(0.8, 0.5)
        XCTAssertGreaterThan(MaskMath.alpha(at: point, mask: radial), 0.5)
        radial.rotationDegrees = 90
        XCTAssertLessThan(MaskMath.alpha(at: point, mask: radial), 0.1)
        let extent = CGRect(x: 0, y: 0, width: 100, height: 100)
        let renderedMask = MaskRenderer.alphaImage(for: radial, extent: extent)
        let cg = try XCTUnwrap(CIContext().createCGImage(renderedMask, from: extent))
        let bitmap = NSBitmapImageRep(cgImage: cg)
        XCTAssertLessThan(try XCTUnwrap(bitmap.colorAt(x: 80, y: 50)).redComponent, 0.2)
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: 50, y: 80)).redComponent, 0.5)
        XCTAssertEqual(try JSONDecoder().decode(EditMask.self, from: JSONEncoder().encode(radial)), radial)
        let oldJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(radial)) as! [String: Any]
        var withoutAngle = oldJSON
        withoutAngle.removeValue(forKey: "rotationDegrees")
        XCTAssertNil(try JSONDecoder().decode(EditMask.self, from: JSONSerialization.data(withJSONObject: withoutAngle)).rotationDegrees)
    }

    func testGlobalAndLocalMaskComposeInSavedOrder() throws {
        let source = CIImage(color: CIColor(red: 0.2, green: 0.2, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        var global = ColorState()
        global.setEffective(.exposure, to: 0.5)
        var mask = EditMask(name: "Center", kind: .radial)
        mask.adjustment[.exposure] = 0.5
        let context = CIContext()
        func pixel(_ masks: [EditMask], _ x: Int, _ y: Int) throws -> CGFloat {
            let rendered = CoreRenderer.render(source, color: global, masks: masks)
            let image = try XCTUnwrap(context.createCGImage(rendered, from: source.extent))
            return try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)).redComponent
        }
        let globalCenter = try pixel([], 32, 32)
        let maskedCenter = try pixel([mask], 32, 32)
        XCTAssertGreaterThan(maskedCenter, globalCenter + 0.03)
        XCTAssertEqual(try pixel([mask], 0, 0), try pixel([], 0, 0), accuracy: 0.03)
        mask.enabled = false
        XCTAssertEqual(try pixel([mask], 32, 32), globalCenter, accuracy: 0.03)
    }

    func testFitAndFillFrameWithoutStretching() throws {
        let source = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 200))
        let context = CIContext()
        let fit = CoreRenderer.applyOutputFrame(source, frame: OutputFrame(width: 200, height: 200, mode: .fit))
        let fill = CoreRenderer.applyOutputFrame(source, frame: OutputFrame(width: 200, height: 200, mode: .fill))
        XCTAssertEqual(fit.extent.size, CGSize(width: 200, height: 200))
        XCTAssertEqual(fill.extent.size, CGSize(width: 200, height: 200))
        let fitBitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.createCGImage(fit, from: fit.extent)))
        let fillBitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.createCGImage(fill, from: fill.extent)))
        XCTAssertLessThan(try XCTUnwrap(fitBitmap.colorAt(x: 10, y: 100)).redComponent, 0.05)
        XCTAssertGreaterThan(try XCTUnwrap(fitBitmap.colorAt(x: 100, y: 100)).redComponent, 0.95)
        XCTAssertGreaterThan(try XCTUnwrap(fillBitmap.colorAt(x: 10, y: 100)).redComponent, 0.95)
        for mode in [FrameMode.fit, .fill] {
            let frame = OutputFrame(width: 1080, height: 1920, mode: mode)
            let input = NormalizedPoint(0.3, 0.7)
            let shown = frame.outputPoint(fromInputNormalized: input, inputSize: CGSize(width: 800, height: 1000))
            let restored = frame.inputPoint(fromOutputNormalized: shown, inputSize: CGSize(width: 800, height: 1000))
            XCTAssertEqual(restored.x, input.x, accuracy: 0.000001)
            XCTAssertEqual(restored.y, input.y, accuracy: 0.000001)
        }
    }
}
