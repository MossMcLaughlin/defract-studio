import XCTest
import AVFoundation
import ImageIO
import CryptoKit
import Vision
import AppKit
import Combine
import EditorCore

final class MediaIntegrationTests: XCTestCase {
    func testFreeCropDragAnchorsOppositeEdgesAtZoom() {
        let source = CGSize(width: 1200, height: 800)
        let bounds = CGRect(origin: .zero, size: source)
        let initial = Geometry()
        let corner = CGPoint(x: 0, y: 0)
        let fit = CropDrag(geometry: initial, sourceSize: source, scale: 0.5, handle: corner)
        let zoom = CropDrag(geometry: initial, sourceSize: source, scale: 1, handle: corner)
        let cropped = fit.geometry(after: CGSize(width: 150, height: 100))
        XCTAssertEqual(cropped, zoom.geometry(after: CGSize(width: 300, height: 200)))
        XCTAssertEqual(cropped.aspect, .free)
        XCTAssertEqual(cropped.cropRect(in: bounds), CGRect(x: 300, y: 0, width: 900, height: 600))
        XCTAssertEqual(fit.geometry(after: .zero), initial)
        XCTAssertEqual(fit.geometry(after: CGSize(width: -100, height: -100)), initial)

        let edge = CropDrag(geometry: cropped, sourceSize: source, scale: 1, handle: CGPoint(x: 1, y: 0.5))
        let narrowed = edge.geometry(after: CGSize(width: -200, height: 70))
        XCTAssertEqual(narrowed.cropRect(in: bounds), CGRect(x: 300, y: 0, width: 700, height: 600))
        let move = CropDrag(geometry: narrowed, sourceSize: source, scale: 1, handle: nil)
        XCTAssertEqual(move.geometry(after: CGSize(width: -500, height: -500)).cropRect(in: bounds),
                       CGRect(x: 0, y: 200, width: 700, height: 600))
    }

    func testFixedAspectCropDragKeepsRecipeRotationAndAnchor() {
        for source in [CGSize(width: 1200, height: 800), CGSize(width: 800, height: 1200)] {
            let bounds = CGRect(origin: .zero, size: source)
            var geometry = Geometry()
            geometry.aspect = .fourFive
            geometry.rotateQuarterTurns = 1
            geometry.straightenDegrees = 8
            let original = geometry.cropRect(in: bounds)
            let drag = CropDrag(geometry: geometry, sourceSize: source, scale: 0.5, handle: CGPoint(x: 1, y: 1))
            let shrunk = drag.geometry(after: CGSize(width: -90, height: -70))
            let crop = shrunk.cropRect(in: bounds)
            XCTAssertLessThan(crop.width, original.width)
            XCTAssertEqual(crop.width / crop.height, 0.8, accuracy: 0.0001)
            XCTAssertEqual(crop.minX, original.minX, accuracy: 0.0001)
            XCTAssertEqual(crop.maxY, original.maxY, accuracy: 0.0001)
            XCTAssertTrue(bounds.insetBy(dx: -0.001, dy: -0.001).contains(crop))
            XCTAssertEqual(shrunk.rotateQuarterTurns, geometry.rotateQuarterTurns)
            XCTAssertEqual(shrunk.straightenDegrees, geometry.straightenDegrees)
        }
    }

    @MainActor func testCropEntryAndDragKeepOneUndoAndReopenGeometry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recipe = try await previewRecipe("photos/P7310233.JPG")
        let model = EditorModel(store: ProjectStore(directory: folder))
        model.items = [EditHistory(recipe)]
        model.select(recipe.id)
        model.temporaryHand = true
        model.toggleCropEditing()
        XCTAssertFalse(model.temporaryHand)
        model.toggleCropEditing()
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.draft?.geometry, recipe.geometry)

        model.toggleCropEditing()
        let drag = CropDrag(geometry: recipe.geometry, sourceSize: CGSize(width: 1536, height: 2048),
                            scale: 0.5, handle: CGPoint(x: 1, y: 1))
        model.beginGesture()
        model.change { $0.geometry = drag.geometry(after: CGSize(width: -50, height: -80)) }
        let final = drag.geometry(after: CGSize(width: -100, height: -150))
        model.change { $0.geometry = final }
        model.endGesture()
        model.toggleCropEditing()
        XCTAssertEqual(model.draft?.geometry, final)
        XCTAssertEqual(model.draft?.color, recipe.color)
        model.undo()
        XCTAssertEqual(model.draft?.geometry, recipe.geometry)
        XCTAssertFalse(model.canUndo)
        model.redo()
        XCTAssertEqual(model.draft?.geometry, final)

        let url = folder.appendingPathComponent("Crop.defractproject")
        try model.saveProject(to: url)
        model.openProject(url)
        XCTAssertEqual(model.draft?.geometry, final)
        XCTAssertFalse(model.cropEditing)
    }

    @MainActor func testLateBrushEventsCannotChangeAnotherSource() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var a = try await previewRecipe("photos/P8110319.JPG")
        var b = try await previewRecipe("photos/P8170533.JPG")
        var brush = EditMask(name: "Brush", kind: .brush)
        brush.strokes = [BrushStroke(operation: .add, points: [EditorCore.NormalizedPoint(0.2, 0.2)], size: 0.05, feather: 0.3)]
        a.masks = [brush]; brush.id = UUID(); b.masks = [brush]
        let model = EditorModel(store: ProjectStore(directory: folder))
        model.items = [a, b].map(EditHistory.init); model.select(a.id)
        model.beginStroke(at: EditorCore.NormalizedPoint(0.3, 0.3))
        model.select(b.id)
        let untouched = model.draft?.masks
        model.extendStroke(to: EditorCore.NormalizedPoint(0.7, 0.7)); model.endStroke()
        XCTAssertEqual(model.draft?.masks, untouched, "A late drag event must not append to the newly selected mask")
    }

    @MainActor func testBrushLifecycleKeepsEndpointsAndOneUndo() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let recipe=try await previewRecipe("photos/P8110319.JPG")
        let model=EditorModel(store:ProjectStore(directory:folder))
        model.items=[EditHistory(recipe)]; model.select(recipe.id); model.sourceSize=CGSize(width:1536,height:2048)
        model.addMask(.brush)
        let before=try XCTUnwrap(model.draft)
        XCTAssertTrue(model.beginStroke(at:EditorCore.NormalizedPoint(0.1,0.1)))
        for i in 1...120 { model.extendStroke(to:EditorCore.NormalizedPoint(0.1+Double(i)/150,0.1+Double(i%20)/50)) }
        model.extendStroke(to:EditorCore.NormalizedPoint(0.90001,0.10001),final:true)
        model.extendStroke(to:EditorCore.NormalizedPoint(0.2,0.8),disconnected:true)
        model.extendStroke(to:EditorCore.NormalizedPoint(0.3,0.9),final:true)
        model.endStroke()
        let painted=try XCTUnwrap(model.draft)
        XCTAssertEqual(painted.masks[0].strokes.count,2)
        XCTAssertEqual(painted.masks[0].strokes[0].points.last,EditorCore.NormalizedPoint(0.90001,0.10001))
        model.undo(); XCTAssertEqual(model.draft?.masks,before.masks)
        model.redo(); XCTAssertEqual(model.draft?.masks,painted.masks)
        let project=folder.appendingPathComponent("Brush.defractproject")
        model.beginStroke(at:EditorCore.NormalizedPoint(0.4,0.4))
        try model.saveProject(to:project)
        let saved=model.draft?.masks
        XCTAssertFalse(model.extendStroke(to:EditorCore.NormalizedPoint(0.7,0.7)))
        XCTAssertEqual(model.draft?.masks,saved)
        model.beginStroke(at:EditorCore.NormalizedPoint(0.8,0.8)); model.maskTool = .hand
        XCTAssertFalse(model.extendStroke(to:EditorCore.NormalizedPoint(0.9,0.9)))
        model.addMask(.radial)
        let radial=try XCTUnwrap(model.selectedMaskID)
        let oldCenter=try XCTUnwrap(model.selectedMask?.center)
        model.beginGesture(); model.updateMask { $0.center=EditorCore.NormalizedPoint(0.3,0.4) }
        model.selectMask(radial)
        model.undo(); XCTAssertEqual(model.selectedMask?.center,oldCenter,"Selecting a mask must finish a handle gesture as well as a brush")
    }

    @MainActor func testCanvasPointerFeedbackClippingAndHandIsolation() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let recipe=try await previewRecipe("photos/P8170533.JPG")
        let model=EditorModel(store:ProjectStore(directory:folder))
        model.items=[EditHistory(recipe)]; model.select(recipe.id); model.addMask(.brush)
        model.sourceSize=CGSize(width:4000,height:3000)
        let p=CanvasProjection(sourceSize:model.sourceSize,geometry:recipe.geometry,frame:nil,
                               viewSize:CGSize(width:800,height:600),zoom:2,pan:.zero)
        let input=PhotoCanvasInput.PointerView(frame:CGRect(x:0,y:0,width:800,height:600))
        var pan=CGSize.zero
        input.configure(model:model,projection:p,masks:true,onPan:{pan=$0},onScroll:{_,_ in})
        input.beginPointer(at:CGPoint(x:100,y:100),pan:false)
        XCTAssertTrue(input.hasImmediateFeedback,"Pointer down must not wait for materialization")
        input.continuePointer(to:CGPoint(x:900,y:300),ending:false)
        input.continuePointer(to:CGPoint(x:300,y:500),ending:false)
        input.continuePointer(to:CGPoint(x:200,y:200),ending:true)
        let painted=try XCTUnwrap(model.selectedMask)
        XCTAssertEqual(painted.strokes.count,2,"Re-entry must not join hidden source regions")
        XCTAssertEqual(painted.strokes.last?.points.last,p.sourcePoint(CGPoint(x:200,y:200)))
        model.undo(); XCTAssertTrue(model.selectedMask?.strokes.isEmpty == true)
        model.redo(); XCTAssertEqual(model.selectedMask,painted)
        input.beginPointer(at:CGPoint(x:200,y:200),pan:true)
        input.continuePointer(to:CGPoint(x:350,y:300),ending:true)
        XCTAssertEqual(pan,CGSize(width:150,height:100)); XCTAssertEqual(model.selectedMask,painted)
        XCTAssertTrue(input.spaceKey(down:true,at:CGPoint(x:200,y:200),textEditing:false,command:false))
        XCTAssertTrue(model.temporaryHand)
        input.beginPointer(at:CGPoint(x:200,y:200),pan:true)
        input.continuePointer(to:CGPoint(x:250,y:250),ending:true)
        XCTAssertTrue(input.spaceKey(down:false,at:CGPoint(x:900,y:900),textEditing:true,command:true))
        XCTAssertFalse(model.temporaryHand,"Accepted Space must release after focus/modifier changes")
        XCTAssertEqual(model.selectedMask,painted); XCTAssertEqual(model.maskTool,.edit)
        XCTAssertFalse(input.spaceKey(down:true,at:CGPoint(x:200,y:200),textEditing:true,command:false))
        XCTAssertFalse(input.spaceKey(down:false,at:CGPoint(x:200,y:200),textEditing:false,command:false))
        input.beginPointer(at:CGPoint(x:300,y:300),pan:false)
        var resized=p; resized.viewSize=CGSize(width:700,height:500)
        input.configure(model:model,projection:resized,masks:true,onPan:{_ in},onScroll:{_,_ in})
        let stopped=model.selectedMask
        input.continuePointer(to:CGPoint(x:400,y:300),ending:true)
        XCTAssertEqual(model.selectedMask,stopped,"Resize must finish using the original coordinate mapping")
        var publications = 0
        let observation = model.objectWillChange.sink { publications += 1 }
        input.detach()
        withExtendedLifetime(observation) {
            XCTAssertEqual(publications, 0, "An idle SwiftUI teardown must not publish model changes")
        }
    }

    @MainActor func testEasySubjectLifecycleAndStaleSegmentation() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let segment=DeferredSubject()
        let model=EditorModel(store:ProjectStore(directory:folder), segmentSubject:{ try await segment.run($0) })
        let a=try await previewRecipe("photos/P8110319.JPG"), b=try await previewRecipe("photos/P8170533.JPG")
        model.items=[a,b].map(EditHistory.init); model.select(a.id)
        let analysisFlag=model.draft?.renderWithAnalysis
        model.detectSubject(easy:true)
        for _ in 0..<200 { if await segment.count == 1 { break }; try await Task.sleep(for:.milliseconds(5)) }
        model.select(b.id); model.detectSubject(easy:true)
        for _ in 0..<200 { if await segment.count == 2 { break }; try await Task.sleep(for:.milliseconds(5)) }
        let png=try XCTUnwrap(CIContext().pngRepresentation(of:CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:16,height:16)),format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!))
        await segment.complete(0,data:png)
        try await Task.sleep(for:.milliseconds(30))
        XCTAssertTrue(model.detectingSubject); XCTAssertNil(model.easySubject)
        model.beginGesture(); model.setEasy { $0.light=12 }
        await segment.complete(1,data:png)
        try await Task.sleep(for:.milliseconds(50))
        XCTAssertNil(model.easySubject,"Async selection must not split an active slider transaction")
        model.setEasy { $0.light=25 }; model.endGesture()
        try await workflowWait { model.easySubject != nil }
        let global=model.draft?.color
        model.undo(); XCTAssertNil(model.easySubject); XCTAssertEqual(model.draft?.color,global)
        model.redo(); XCTAssertNotNil(model.easySubject)
        let subjectID=try XCTUnwrap(model.easySubject?.id)
        XCTAssertEqual(model.easySubject?.subjectEnhancement,0)
        XCTAssertEqual(model.draft?.renderWithAnalysis,analysisFlag)
        model.detectSubject(easy:true)
        XCTAssertEqual(model.draft?.masks.count,1)
        let calls=await segment.count; XCTAssertEqual(calls,2)
        model.beginGesture(); model.setEnhanceSubject(25); model.setEnhanceSubject(50); model.endGesture()
        model.selectMask(subjectID); model.updateMask { $0.setEffective(.exposure,to:0.8) }
        let delta=model.easySubject?.adjustment
        model.setEnhanceSubject(-50); XCTAssertEqual(model.easySubject?.adjustment,delta)
        model.undo(); XCTAssertEqual(model.easySubject?.subjectEnhancement,50)
        model.redo(); XCTAssertEqual(model.easySubject?.subjectEnhancement,-50)
        let project=folder.appendingPathComponent("Subject.defractproject")
        try model.saveProject(to:project); model.openProject(project)
        XCTAssertEqual(model.easySubject?.adjustment,delta); XCTAssertEqual(model.easySubject?.subjectEnhancement,-50)
        model.setEnhanceSubject(0); XCTAssertEqual(model.easySubject?.id,subjectID)
        model.deleteSelectedMask(); XCTAssertNil(model.easySubject)
        model.undo(); XCTAssertNotNil(model.easySubject)
        var video=a; video.id=UUID(); video.kind = .video
        model.items.append(EditHistory(video)); model.select(video.id)
        XCTAssertNil(model.easySubject); model.detectSubject(easy:true)
        let finalCalls=await segment.count; XCTAssertEqual(finalCalls,2)
    }

    @MainActor func testEasySubjectPreviewAfterSwitchingFromOriginal() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let matte = try XCTUnwrap(CIContext().pngRepresentation(
            of: CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32)),
            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
        let model = EditorModel(store: ProjectStore(directory: folder), segmentSubject: { _ in matte })
        let recipes = try await [previewRecipe("photos/P8110319.JPG"),
                                 previewRecipe("photos/P8170533.JPG"),
                                 previewRecipe("photos/P9010603.JPG")]
        model.items = recipes.map(EditHistory.init)
        var deliveries: [PhotoPreviewDelivery] = []
        let observation = model.$image.compactMap { $0 }.sink { deliveries.append(PhotoPreviewDelivery($0)) }
        defer { observation.cancel() }
        for (index, recipe) in recipes.enumerated() {
            if index > 0 { model.showingOriginal = true; model.refresh() }
            model.select(recipe.id)
            XCTAssertFalse(model.showingOriginal, "Original comparison must not hide edits on the next photo")
            model.detectSubject(easy: true)
            try await workflowWait { model.easySubject != nil && !model.detectingSubject
                && model.image != nil && model.deliveredPhotoRevision == model.previewRevision }
            let neutral = try XCTUnwrap(deliveries.last?.fingerprint)
            let first = deliveries.count
            model.beginGesture()
            for step in 1...12 {
                model.setEnhanceSubject(Double(step) * (index == 1 ? -6 : 6))
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(deliveries.dropFirst(first).contains { $0.longEdge == 900 },
                          "Subject editing must publish during the drag on every photo")
            model.endGesture()
            try await workflowWait { model.image != nil && model.deliveredPhotoRevision == model.previewRevision }
            XCTAssertNotEqual(deliveries.last?.fingerprint, neutral, "Enhance Subject must change the final preview")
            let expected = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: recipe.sourcePath),
                                                         recipe: XCTUnwrap(model.draft), maxPixelSize: 1800)
            let actual = try XCTUnwrap(model.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            XCTAssertEqual(PhotoPreviewDelivery.pixels(actual), PhotoPreviewDelivery.pixels(expected))
            XCTAssertNil(model.error)
        }
        // Reselecting the same photo leaves an explicit comparison intact.
        model.showingOriginal = true; model.select(try XCTUnwrap(model.selectedID))
        XCTAssertTrue(model.showingOriginal)
        try model.saveProject(to: folder.appendingPathComponent("Preview.defractproject"))
        model.newProject()
        XCTAssertFalse(model.showingOriginal, "Original comparison must not leak into a new workspace")
    }

    @MainActor func testSubjectFailureHasNoPhantomMask() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let model=EditorModel(store:ProjectStore(directory:folder),segmentSubject:{ _ in
            throw NSError(domain:"Subject",code:1,userInfo:[NSLocalizedDescriptionKey:"No suitable subject found. Use Brush to select it manually."])
        })
        let recipe=try await previewRecipe("photos/P8110319.JPG")
        model.items=[EditHistory(recipe)];model.select(recipe.id);model.addMask(.radial)
        let original=model.draft?.masks
        model.detectSubject(easy:true)
        try await workflowWait { !model.detectingSubject }
        XCTAssertEqual(model.draft?.masks,original);XCTAssertNil(model.easySubject)
        XCTAssertTrue(model.error?.contains("Use Brush") == true)
    }

    @MainActor func testPhotoPreviewPublishesDuringContinuousEdits() async throws {
        let url = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        let original = try checksum(url)
        var base = try await workflowRecipe("photos/P8110319.JPG")
        base.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: url, recipe: base,
            identity: SourceNoiseAnalysis.identity(recipe: base, url: url))
        base.renderWithAnalysis = true
        base.color.setEasy({ $0.waterColor = 40; $0.colorRecovery = 40; $0.light = 30; $0.visibility = 40 },
                           observations: SourceObservations(recipe: base))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for demanding in [false, true] {
            var recipe = base
            if demanding {
                recipe.color.setEffective(.clarity, to: 60); recipe.color.setEffective(.dehaze, to: 50)
                recipe.detail.colorNoise = 60; recipe.detail.luminanceNoise = 25; recipe.detail.sharpening = 60
            }
            let probe = PhotoPreviewRenderProbe()
            let model = EditorModel(store: ProjectStore(directory: folder), renderPhoto: { try probe.render($0, $1, $2, $3) })
            model.items = [EditHistory(recipe)]; model.select(recipe.id)
            var deliveries: [PhotoPreviewDelivery] = []
            let subscription = model.$image.compactMap { $0 }.sink { deliveries.append(PhotoPreviewDelivery($0)) }
            defer { subscription.cancel() }
            try await workflowWait { model.image != nil }
            for period in [10, 40] {
                let first = deliveries.count, calls = probe.records.count, start = CFAbsoluteTimeGetCurrent()
                var last = start
                model.beginGesture()
                for step in 0..<40 {
                    last = CFAbsoluteTimeGetCurrent()
                    model.change { $0.color.setEffective(.exposure, to: recipe.color.effective[.exposure] + Double(step) * 0.01) }
                    try await Task.sleep(for: .milliseconds(period))
                }
                let during = deliveries.dropFirst(first).filter { $0.time <= last && $0.longEdge == 900 }
                XCTAssertGreaterThan(during.count, 2)
                XCTAssertGreaterThan(Set(during.map(\.fingerprint)).count, 2)
                let expected = try MediaIO.photoPreviewCGImage(url: url, recipe: XCTUnwrap(model.draft), maxPixelSize: 900)
                let fingerprint = SHA256.hash(data: PhotoPreviewDelivery.pixels(expected, size: CGSize(width: 64, height: 64)))
                try await workflowWait { deliveries.last?.longEdge == 900 && deliveries.last?.fingerprint == fingerprint }
                let final = try XCTUnwrap(deliveries.last)
                XCTAssertEqual(PhotoPreviewDelivery.pixels(try XCTUnwrap(model.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))), PhotoPreviewDelivery.pixels(expected))
                let end = CFAbsoluteTimeGetCurrent(); model.endGesture()
                try await workflowWait { deliveries.dropFirst(first).contains { $0.time >= end && $0.longEdge == 1800 } }
                let idle = try XCTUnwrap(deliveries.last)
                let expectedIdle = try MediaIO.photoPreviewCGImage(url: url, recipe: XCTUnwrap(model.draft), maxPixelSize: 1800)
                XCTAssertEqual(PhotoPreviewDelivery.pixels(try XCTUnwrap(model.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))), PhotoPreviewDelivery.pixels(expectedIdle))
                XCTAssertEqual(probe.maximumActive, 1)
                let count = probe.records.count - calls
                print("ENGINE02_CONTINUOUS demanding=\(demanding) period=\(period) during=\(during.count) renders=\(count) first_ms=\(((during.first?.time ?? start)-start)*1000) final900_ms=\((final.time-last)*1000) idle1800_ms=\((idle.time-end)*1000)")
            }
            XCTAssertNil(model.error)
        }
        XCTAssertEqual(try checksum(url), original)
    }

    @MainActor func testPhotoPreviewBoundsAndInvalidatesSourceAndWorkspace() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = try await previewRecipe("photos/P8110319.JPG"), b = try await previewRecipe("photos/P8170533.JPG")
        let probe = PhotoPreviewRenderProbe()
        defer { probe.release() }
        let model = EditorModel(store: ProjectStore(directory: folder), renderPhoto: { try probe.render($0, $1, $2, $3) })
        model.items = [a, b].map(EditHistory.init); model.select(a.id)
        try await workflowWait { model.image != nil }
        var deliveries: [PhotoPreviewDelivery] = []
        let subscription = model.$image.compactMap { $0 }.sink { deliveries.append(PhotoPreviewDelivery($0)) }
        defer { subscription.cancel() }
        probe.holdNext(); model.beginGesture(); model.change { $0.color.setEffective(.exposure, to: 0.2) }
        try await workflowWait { probe.heldCount == 1 }
        for step in 0..<40 { model.change { $0.color.setEffective(.exposure, to: Double(step) * 0.01) } }
        XCTAssertEqual(probe.active, 1)
        model.select(b.id)
        let switched = deliveries.count
        XCTAssertNil(model.image)
        probe.release()
        try await workflowWait { model.image?.size.width == 1800 }
        XCTAssertTrue(deliveries.dropFirst(switched).allSatisfy { $0.width == 1800 && $0.height == 1350 })
        XCTAssertEqual(probe.maximumActive, 1)
        XCTAssertFalse(probe.records.contains { $0.source == a.id && $0.exposure == 0.39 })

        probe.holdNext(); model.beginGesture(); model.change { $0.color.setEffective(.exposure, to: 0.4) }
        try await workflowWait { probe.heldCount == 2 }
        let project = folder.appendingPathComponent("Queued.defractproject")
        try model.saveProject(to: project) // Finishes the gesture and requests the final quality.
        model.newProject(); XCTAssertNil(model.image)
        model.openProject(project)
        let opened = deliveries.count
        probe.release()
        try await workflowWait { deliveries.count > opened }
        XCTAssertTrue(deliveries.dropFirst(opened).allSatisfy { $0.longEdge == 1800 })
        XCTAssertEqual(model.draft?.id, b.id)
        XCTAssertEqual(model.draft?.color.effective[.exposure], 0.4)
        XCTAssertEqual(probe.maximumActive, 1)
        XCTAssertNil(model.error)
    }

    @MainActor func testPhotoPreviewShortStepMasksAndUndo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var recipe = try await previewRecipe("photos/P8110319.JPG")
        var mask = EditMask(name: "Local", kind: .radial); mask.adjustment[.exposure] = 0.25
        recipe.masks = [mask]
        let probe = PhotoPreviewRenderProbe()
        defer { probe.release() }
        let model = EditorModel(store: ProjectStore(directory: folder), renderPhoto: { try probe.render($0, $1, $2, $3) })
        model.items = [EditHistory(recipe)]; model.select(recipe.id)
        var deliveries: [PhotoPreviewDelivery] = []
        let subscription = model.$image.compactMap { $0 }.sink { deliveries.append(PhotoPreviewDelivery($0)) }
        defer { subscription.cancel() }
        try await workflowWait { model.image != nil }
        let first = deliveries.count, t = CFAbsoluteTimeGetCurrent()
        model.beginGesture(); model.setEasy { $0.waterColor = 25 }
        try await workflowWait { deliveries.count > first }
        XCTAssertEqual(deliveries.last?.longEdge, 900)
        XCTAssertLessThan(deliveries.last!.time - t, 1)
        model.endGesture()
        try await workflowWait { deliveries.last?.longEdge == 1800 }
        XCTAssertEqual(model.items[0].undoStack.count, 1)
        let beforeStep = deliveries.count
        model.change { $0.color.setEffective(.exposure, to: 0.3) }
        try await workflowWait { deliveries.count > beforeStep }
        XCTAssertEqual(deliveries.last?.longEdge, 1800)

        probe.holdNext(); model.beginGesture(); model.updateMask { $0.adjustment[.exposure] = 0.7 }
        try await workflowWait { probe.heldCount == 1 }
        model.showingOriginal = true; model.refresh(); model.undo()
        let undo = deliveries.count
        probe.release()
        try await workflowWait { deliveries.count > undo }
        XCTAssertTrue(deliveries.dropFirst(undo).allSatisfy { $0.longEdge == 1800 })
        model.showingOriginal = false; model.redo()
        let last = deliveries.count
        try await workflowWait { deliveries.count > last }
        let expected = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: recipe.sourcePath), recipe: XCTUnwrap(model.draft), maxPixelSize: 1800)
        XCTAssertEqual(PhotoPreviewDelivery.pixels(try XCTUnwrap(model.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))), PhotoPreviewDelivery.pixels(expected))
        XCTAssertEqual(model.draft?.masks.first?.adjustment[.exposure], 0.7)
        XCTAssertEqual(probe.maximumActive, 1)
        XCTAssertNil(model.error)
    }

    @MainActor private func previewRecipe(_ path: String) async throws -> EditRecipe {
        var recipe = try await workflowRecipe(path)
        recipe.noiseAnalysis = NoiseAnalysis(identity: try SourceNoiseAnalysis.identity(recipe: recipe, url: URL(fileURLWithPath: recipe.sourcePath)), chromaSigma: 0, luminanceSigma: 0, confidence: 1, validTiles: 12, frameCount: 1)
        recipe.renderWithAnalysis = true
        return recipe
    }

    func testShallowWaterSignedResponseAndDecodedExport() async throws {
        for path in ["photos/B663700C-50E6-4C26-B95F-25C7E5F271E9.JPG", "videos/GX011176.MP4"] {
            let url = fixtures.appendingPathComponent("test_media/" + path)
            let hash = try checksum(url)
            var recipe = try await workflowRecipe(path)
            if recipe.kind == .video {
                recipe.videoTrim.startSeconds = 0.2; recipe.videoTrim.endSeconds = 1.2
                recipe.outputFrame = OutputFrame(width: 540, height: 960, mode: .fit)
            }
            let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: url)
            recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: url, recipe: recipe, identity: identity)
            let observations = SourceObservations(recipe: recipe)
            if recipe.kind == .video { XCTAssertLessThan(observations.scene?.water?.confidence ?? 1, 0.03) }
            let profile = recipe.noiseAnalysis
            func frame(_ grade: EditRecipe) async throws -> CGImage {
                if grade.kind == .photo { return try MediaIO.photoPreviewCGImage(url: url, recipe: grade, maxPixelSize: 320) }
                let item = try await MediaIO.videoItem(url: url, recipe: grade)
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                g.appliesPreferredTrackTransform = true; g.videoComposition = item.videoComposition
                g.maximumSize = CGSize(width: 320, height: 320)
                g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
                return try await g.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
            }
            let neutral = try await frame(recipe)
            var lastDifference = 0.0
            for coordinate in [-20.0, -40, -60, 40, 70] {
                recipe.color.setEasy({ $0.waterColor = coordinate }, observations: observations)
                let image = try await frame(recipe)
                let difference = meanRGBDifference(neutral, image)
                print("TASK07_SHALLOW \(recipe.kind) W\(coordinate) mean_rgb_difference=\(difference)")
                // This catches an inert/very weak mapping; it is not an aesthetic score.
                XCTAssertGreaterThan(difference, coordinate < 0 ? 0.006 : 0.003)
                if coordinate < 0 { XCTAssertGreaterThan(difference, lastDifference); lastDifference = difference }
                XCTAssertEqual(recipe.noiseAnalysis, profile)
            }
            recipe.color.setEasy({ $0.waterColor = -40 }, observations: observations)
            let expected = try await frame(recipe)
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + (recipe.kind == .photo ? ".png" : ".mp4"))
            defer { try? FileManager.default.removeItem(at: output) }
            let decoded: CGImage
            if recipe.kind == .photo {
                try MediaIO.exportPhoto(url: url, to: output, recipe: recipe, format: .png)
                decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil)), 0, nil))
            } else {
                try await MediaIO.exportVideo(url: url, to: output, recipe: recipe)
                let asset = AVURLAsset(url: output)
                let audio = try await asset.loadTracks(withMediaType: .audio)
                XCTAssertFalse(audio.isEmpty)
                let g = AVAssetImageGenerator(asset: asset)
                g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 320, height: 320)
                g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
                decoded = try await g.image(at: CMTime(seconds: 0.3, preferredTimescale: 600)).image
            }
            let difference = meanRGBDifference(expected, decoded)
            print("TASK07_SHALLOW_EXPORT \(recipe.kind) mean_rgb_difference=\(difference)")
            XCTAssertLessThan(difference, 0.05)
            XCTAssertGreaterThan(decoded.height, decoded.width)
            XCTAssertEqual(try checksum(url), hash)
        }
    }

    @MainActor func testWorkflowVideoMetadataDuringTrimWaitsForCommit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let model = EditorModel(store: ProjectStore(directory: folder), analyzeSource: { try await gate.request($0, $1, $2) })
        model.importURLs([fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")])
        XCTAssertNil(model.draft?.sourceColor)
        model.beginGesture()
        model.change { $0.videoTrim.startSeconds = 0.2; $0.videoTrim.endSeconds = 1.2 }
        try await workflowWait { model.draft?.sourceColor != nil }
        try await Task.sleep(for: .milliseconds(50))
        let beforeCommit = await gate.count
        XCTAssertEqual(beforeCommit, 0)
        XCTAssertNil(model.draft?.noiseAnalysis)
        model.endGesture()
        try await workflowWait { await gate.count == 1 }
        await gate.complete(0)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        XCTAssertEqual(model.draft?.noiseAnalysis?.identity.trim, model.draft?.videoTrim)
        XCTAssertEqual(model.draft?.sourceColor?.sourceBitDepth, 10)
        XCTAssertTrue(model.draft?.color.effective.isNeutral == true)
        XCTAssertNil(model.error)
    }

    @MainActor func testWorkflowTrimSupersessionAndCachedUndo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let model = EditorModel(store: ProjectStore(directory: folder), analyzeSource: { try await gate.request($0, $1, $2) })
        let video = try await workflowRecipe("videos/GX011247.MP4")
        model.items = [EditHistory(video)]; model.select(video.id)
        try await workflowWait { await gate.count == 1 }
        await gate.complete(0)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        model.setEasy { $0.waterColor = 40; $0.visibility = 40 }
        let initial = try XCTUnwrap(model.draft)
        model.change { $0.videoTrim.startSeconds = 0.2; $0.videoTrim.endSeconds = 1.2 }
        try await workflowWait { await gate.count == 2 }
        model.beginGesture()
        model.change { $0.videoTrim.startSeconds = 0.4 }
        model.change { $0.videoTrim.startSeconds = 0.5 }
        await gate.complete(1)
        try await workflowWait { await gate.finished == 2 }
        XCTAssertNil(model.draft?.noiseAnalysis)
        model.endGesture()
        try await workflowWait { await gate.count == 3 }
        model.undo()
        try await workflowWait { await gate.count == 4 }
        model.undo()
        XCTAssertEqual(model.draft?.videoTrim, initial.videoTrim)
        XCTAssertEqual(model.draft?.noiseAnalysis, initial.noiseAnalysis)
        await gate.complete(2); await gate.complete(3)
        try await workflowWait { await gate.finished == 4 }
        XCTAssertEqual(model.draft?.noiseAnalysis, initial.noiseAnalysis)
        XCTAssertEqual(model.draft?.color, initial.color)
        XCTAssertNil(model.error)
        let count = await gate.count, cancelled = await gate.cancelledCompletions
        XCTAssertEqual(count, 4); XCTAssertEqual(cancelled, 3)
    }

    @MainActor func testWorkflowRejectsWrongIdentityAndStaleFailure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let model = EditorModel(store: ProjectStore(directory: folder), analyzeSource: { try await gate.request($0, $1, $2) })
        let first = try await workflowRecipe("photos/P8110319.JPG")
        let second = try await workflowRecipe("photos/P9010603.JPG")
        model.items = [first, second].map(EditHistory.init); model.select(first.id)
        try await workflowWait { await gate.count == 1 }
        let wrong = try SourceNoiseAnalysis.identity(recipe: second, url: URL(fileURLWithPath: second.sourcePath))
        await gate.complete(0, identity: wrong)
        try await workflowWait { await gate.finished == 1 }
        // Give the collector an actor turn to retire the rejected request.
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertNil(model.draft?.noiseAnalysis)
        model.select(first.id)
        try await workflowWait { await gate.count == 2 }
        await gate.complete(1)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        model.select(second.id)
        try await workflowWait { await gate.count == 3 }
        model.select(first.id)
        await gate.complete(2, fail: true)
        try await workflowWait { await gate.finished == 3 }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.draft?.noiseAnalysis?.identity.sourcePath, first.sourcePath)
        model.change { $0.sourcePath = folder.appendingPathComponent("Unavailable.jpg").path }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(model.draft?.noiseAnalysis)
        XCTAssertNil(model.image)
        XCTAssertNil(model.player)
        XCTAssertTrue(model.error?.contains("Source is missing") == true)
    }

    @MainActor func testWorkflowVideoItemClearsTrimLimitAndSeeksIntoTrim() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let model = EditorModel(store: ProjectStore(directory: folder), analyzeSource: { try await gate.request($0, $1, $2) })
        let video = try await workflowRecipe("videos/GX011247.MP4")
        model.items = [EditHistory(video)]; model.select(video.id)
        try await workflowWait { model.player?.currentItem != nil }
        let player = try XCTUnwrap(model.player), item = try XCTUnwrap(player.currentItem)
        defer { player.pause() }
        model.change { $0.videoTrim.endSeconds = 1 }
        try await workflowWait { item.forwardPlaybackEndTime.isValid && abs(item.forwardPlaybackEndTime.seconds - 1) < 0.001 }
        model.change { $0.videoTrim.endSeconds = nil }
        try await workflowWait { !item.forwardPlaybackEndTime.isValid }
        await player.seek(to: CMTime(seconds: 0.2, preferredTimescale: 600))
        model.change { $0.videoTrim.startSeconds = 1; $0.videoTrim.endSeconds = 1.6 }
        try await workflowWait { player.currentTime().seconds >= 0.99 }
        XCTAssertTrue(model.player === player)
        XCTAssertTrue(player.currentItem === item)
        model.undo()
        try await workflowWait { !item.forwardPlaybackEndTime.isValid }
        XCTAssertNil(model.error)
        let photo = try await workflowRecipe("photos/P9010603.JPG")
        model.items.append(EditHistory(photo))
        model.select(photo.id)
        XCTAssertNil(model.player)
        XCTAssertNil(model.image)
        XCTAssertEqual(player.rate, 0)
    }

    @MainActor func testWorkflowRealMediaReuseAndCurrentProjectIntegration() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let calls = SourceAnalysisCalls()
        let store = ProjectStore(directory: folder)
        let model = EditorModel(store: store, analyzeSource: { try await calls.analyze($0, $1, $2) })
        let paths = ["photos/P8110319.JPG", "photos/P8170533.JPG", "photos/P9010603.JPG",
                     "videos/GX011123.MP4", "videos/GX011247.MP4"]
        var hashes: [(URL, SHA256.Digest)] = [], updateTimes: [Double] = []
        for path in paths {
            let url = fixtures.appendingPathComponent("test_media/" + path)
            hashes.append((url, try checksum(url)))
            model.importURLs([url])
            try await workflowWait { model.draft?.noiseAnalysis != nil }
            let analysis = model.draft?.noiseAnalysis
            model.beginGesture()
            for strength in [40.0, 55, 70] {
                let start = CFAbsoluteTimeGetCurrent()
                model.setEasy { $0.waterColor = strength; $0.colorRecovery = strength; $0.light = strength * 0.7; $0.visibility = strength }
                updateTimes.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
            model.endGesture()
            model.change { $0.color.setEffective(.exposure, to: $0.color.effective[.exposure] + 0.1) }
            let color = model.draft?.color
            model.showingOriginal = true; model.refresh(); model.showingOriginal = false; model.refresh()
            XCTAssertEqual(model.draft?.color, color)
            XCTAssertEqual(model.draft?.noiseAnalysis, analysis)
            XCTAssertNotNil(RenderPlan(recipe: try XCTUnwrap(model.draft)).noiseAnalysis)
        }
        let first = try XCTUnwrap(model.items.first?.current.id)
        model.select(first)
        let snapshot = model.items.map(\.current)
        let project = folder.appendingPathComponent("Real.defractproject")
        try model.saveProject(to: project)
        model.newProject(); model.openProject(project)
        XCTAssertEqual(model.items.map { $0.current.color }, snapshot.map(\.color))
        XCTAssertEqual(model.items.map { $0.current.renderWithAnalysis }, snapshot.map(\.renderWithAnalysis))
        for (url, hash) in hashes { XCTAssertEqual(try checksum(url), hash) }
        let count = await calls.count, mainStarts = await calls.mainThreadStarts
        XCTAssertEqual(count, paths.count); XCTAssertEqual(mainStarts, 0)
        let timings = await calls.timings
        for (name, milliseconds) in timings { print("TASK06_ANALYSIS \(name) ms=\(milliseconds)") }
        let sorted = updateTimes.sorted()
        print("TASK06_SCHEDULING n=\(sorted.count) median_ms=\(sorted[sorted.count/2]) max_ms=\(sorted.last!) requests=\(count)")
    }
    @MainActor private func workflowRecipe(_ path: String) async throws -> EditRecipe {
        let url = fixtures.appendingPathComponent("test_media/" + path)
        var recipe = EditRecipe(sourcePath: url.path, kind: path.hasPrefix("videos/") ? .video : .photo)
        recipe.sourceColor = try await MediaIO.sourceColorDescriptor(url: url, kind: recipe.kind)
        return recipe
    }

    @MainActor private func workflowWait(file: StaticString = #filePath, line: UInt = #line, _ condition: () async -> Bool) async throws {
        for _ in 0..<500 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Workflow condition did not complete", file: file, line: line)
        throw CocoaError(.userCancelled)
    }

    @MainActor func testWorkflowSwitchAndSameProjectReopenRejectStaleAnalysis() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let model = EditorModel(store: ProjectStore(directory: folder), analyzeSource: { try await gate.request($0, $1, $2) })
        let photo = try await workflowRecipe("photos/P8110319.JPG")
        let video = try await workflowRecipe("videos/GX011247.MP4")
        let macro = try await workflowRecipe("photos/P8170533.JPG")
        model.items = [photo, video, macro].map(EditHistory.init)
        model.select(photo.id)
        try await workflowWait { await gate.count == 1 }
        model.select(photo.id); model.refresh()
        model.select(video.id)
        try await workflowWait { await gate.count == 2 }
        model.select(macro.id)
        try await workflowWait { await gate.count == 3 }
        await gate.complete(0); await gate.complete(1)
        try await workflowWait { await gate.finished == 2 }
        XCTAssertNil(model.draft?.noiseAnalysis)
        XCTAssertTrue(model.items.allSatisfy { $0.current.noiseAnalysis == nil })
        await gate.complete(2)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        XCTAssertEqual(model.draft?.noiseAnalysis?.identity.sourcePath, macro.sourcePath)
        model.select(photo.id)
        try await workflowWait { await gate.count == 4 }
        let project = folder.appendingPathComponent("Current.defractproject")
        try model.saveProject(to: project)
        model.newProject(); model.openProject(project)
        try await workflowWait { await gate.count == 5 }
        await gate.complete(3)
        try await workflowWait { await gate.finished == 4 }
        XCTAssertNil(model.draft?.noiseAnalysis)
        await gate.complete(4)
        try await workflowWait { model.draft?.noiseAnalysis?.chromaSigma == 0.005 }
        XCTAssertEqual(model.selectedID, photo.id)
        XCTAssertNil(model.error)
        let cancelled = await gate.cancelledCompletions
        XCTAssertEqual(cancelled, 3)
    }

    @MainActor func testWorkflowGestureCommitAtSelectionSaveAndUndo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let store = ProjectStore(directory: folder)
        let model = EditorModel(store: store, analyzeSource: { try await gate.request($0, $1, $2) })
        let photo = try await workflowRecipe("photos/P8110319.JPG")
        let other = try await workflowRecipe("photos/P9010603.JPG")
        model.items = [photo, other].map(EditHistory.init)
        model.select(photo.id)
        model.beginGesture()
        for value in 20...40 { model.setEasy { $0.waterColor = Double(value) } }
        model.change { $0.geometry.aspect = .fourFive; $0.masks = [EditMask(name: "Local", kind: .radial)] }
        model.image = NSImage(size: NSSize(width: 10, height: 10))
        model.select(other.id)
        XCTAssertNil(model.image)
        XCTAssertEqual(model.items[0].current.color.easy.waterColor, 40)
        XCTAssertEqual(model.items[0].current.geometry.aspect, .fourFive)
        XCTAssertEqual(model.items[0].current.masks.count, 1)
        XCTAssertEqual(model.items[0].undoStack.count, 1)
        model.beginGesture(); model.setEasy { $0.waterColor = 70 }
        let project = folder.appendingPathComponent("Gesture.defractproject")
        try model.saveProject(to: project)
        XCTAssertEqual(model.items[1].current.color.easy.waterColor, 70)
        XCTAssertEqual(model.items[1].undoStack.count, 1)
        let reopened = EditorModel(store: store, analyzeSource: { try await gate.request($0, $1, $2) })
        reopened.openProject(project)
        XCTAssertEqual(reopened.draft?.color.easy.waterColor, 70)
        model.beginGesture(); model.setEasy { $0.light = 30 }
        model.undo()
        XCTAssertEqual(model.draft?.color.easy.light, 0)
        model.redo()
        XCTAssertEqual(model.draft?.color.easy.light, 30)
        model.endGesture()
        XCTAssertEqual(model.items[1].undoStack.count, 2)
    }

    @MainActor func testWorkflowLateAnalysisKeepsFallbackPixelsUntilNextEdit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = DeferredSourceAnalysis()
        defer { Task { await gate.finishAll() } }
        let store = ProjectStore(directory: folder)
        let model = EditorModel(store: store, analyzeSource: { try await gate.request($0, $1, $2) })
        let photo = try await workflowRecipe("photos/P8110319.JPG")
        model.items = [EditHistory(photo)]; model.select(photo.id)
        try await workflowWait { await gate.count == 1 }
        model.beginGesture()
        model.setEasy { $0.waterColor = 40; $0.colorRecovery = 40; $0.light = 30; $0.visibility = 40 }
        model.change { $0.detail.autoProtection = false; $0.color.setEffective(.dehaze, to: 30) }
        let before = try XCTUnwrap(model.draft)
        let pixels = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: photo.sourcePath), recipe: before, maxPixelSize: 900)
        await gate.complete(0)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        XCTAssertEqual(model.draft?.color, before.color)
        let after = try XCTUnwrap(model.draft)
        let late = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: photo.sourcePath), recipe: after, maxPixelSize: 900)
        let difference = meanRGBDifference(pixels, late)
        print("TASK06_LATE_ANALYSIS mean_rgb_difference=\(difference)")
        XCTAssertEqual(difference, 0, accuracy: 0.000001)
        XCTAssertNil(RenderPlan(recipe: after).noiseAnalysis)
        model.endGesture()
        model.change { $0.sourceColor?.fullRange = true }
        try await workflowWait { await gate.count == 2 }
        model.beginGesture()
        model.setEasy { $0.waterColor = 70; $0.colorRecovery = 70; $0.light = 50; $0.visibility = 70 }
        model.endGesture()
        let completed = try XCTUnwrap(model.draft)
        let completedPixels = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: photo.sourcePath), recipe: completed, maxPixelSize: 900)
        await gate.complete(1)
        try await workflowWait { model.draft?.noiseAnalysis != nil }
        let afterCompletion = try XCTUnwrap(model.draft)
        let publishedPixels = try MediaIO.photoPreviewCGImage(url: URL(fileURLWithPath: photo.sourcePath), recipe: afterCompletion, maxPixelSize: 900)
        XCTAssertEqual(meanRGBDifference(completedPixels, publishedPixels), 0, accuracy: 0.000001)
        let project = folder.appendingPathComponent("Fallback.defractproject")
        try model.saveProject(to: project)
        var exported: [CGImage] = []
        for (index, recipe) in [completed, afterCompletion].enumerated() {
            let output = folder.appendingPathComponent("Frozen\(index).png")
            try MediaIO.exportPhoto(url: URL(fileURLWithPath: photo.sourcePath), to: output, recipe: recipe, format: .png)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
            exported.append(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        }
        XCTAssertEqual(meanRGBDifference(exported[0], exported[1]), 0)
        let firstPixels = try XCTUnwrap(exported[0].dataProvider?.data) as Data
        let secondPixels = try XCTUnwrap(exported[1].dataProvider?.data) as Data
        XCTAssertEqual(firstPixels, secondPixels)
        let reopened = EditorModel(store: store, analyzeSource: { try await gate.request($0, $1, $2) })
        reopened.openProject(project)
        XCTAssertNil(RenderPlan(recipe: try XCTUnwrap(reopened.draft)).noiseAnalysis)
        reopened.refresh()
        XCTAssertEqual(reopened.draft?.color, completed.color)
        reopened.change { $0.outputFrame = OutputFrame(width: 900, height: 1200, mode: .fit); $0.videoCodec = .hevc }
        XCTAssertNil(RenderPlan(recipe: try XCTUnwrap(reopened.draft)).noiseAnalysis)
        reopened.undo()
        reopened.beginGesture(); reopened.setEasy { $0.waterColor = 71 }; reopened.endGesture()
        XCTAssertNotNil(RenderPlan(recipe: try XCTUnwrap(reopened.draft)).noiseAnalysis)
        reopened.undo()
        XCTAssertNil(RenderPlan(recipe: try XCTUnwrap(reopened.draft)).noiseAnalysis)
        reopened.redo()
        XCTAssertNotNil(RenderPlan(recipe: try XCTUnwrap(reopened.draft)).noiseAnalysis)
        let count = await gate.count
        XCTAssertEqual(count, 2)
    }
    func testSceneAnalysisUsesFramesInsideSelectedTrim() async throws {
        let url = fixtures.appendingPathComponent("test_media/videos/GX011123.MP4")
        var recipe = EditRecipe(sourcePath: url.path, kind: .video)
        recipe.sourceColor = try await MediaIO.sourceColorDescriptor(url: url, kind: .video)
        recipe.videoTrim.startSeconds = 0.2; recipe.videoTrim.endSeconds = 1.2
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: url)
        let analysis = try await SourceNoiseAnalysis.analyze(url: url, recipe: recipe, identity: identity)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        var frames: [SceneAnalysis] = []
        for fraction in [0.15, 0.5, 0.85] {
            let requested = recipe.videoTrim.startSeconds + fraction
            let frame = try await generator.image(at: CMTime(seconds: requested, preferredTimescale: 600))
            XCTAssertGreaterThanOrEqual(frame.actualTime.seconds, 0.2)
            XCTAssertLessThanOrEqual(frame.actualTime.seconds, 1.2)
            XCTAssertLessThan(abs(frame.actualTime.seconds - requested), 0.04)
            let image = CIImage(cgImage: frame.image)
            let scale = min(1, 1024 / max(image.extent.width, image.extent.height))
            let width = Int((image.extent.width * scale).rounded())
            let height = Int((image.extent.height * scale).rounded())
            var pixels = [Float](repeating: 0, count: width * height * 4)
            pixels.withUnsafeMutableBytes {
                MediaIO.v2Context.render(image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
                    toBitmap: $0.baseAddress!, rowBytes: width * 16,
                    bounds: CGRect(x: 0, y: 0, width: width, height: height),
                    format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!)
            }
            frames.append(try XCTUnwrap(SceneEstimator.frame(pixels, width: width, height: height)))
        }
        XCTAssertEqual(analysis.frameCount, 3)
        XCTAssertEqual(analysis.scene, SceneEstimator.summarize(frames, noise: analysis))
    }

    func testAdaptiveEasyEightBitVideoProfileAndExport() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011123.MP4")
        let original = try checksum(source)
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.videoTrim.startSeconds = 0.2; recipe.videoTrim.endSeconds = 1.2
        recipe.sourceColor = try await MediaIO.sourceColorDescriptor(url: source, kind: .video)
        XCTAssertEqual(recipe.sourceColor?.sourceBitDepth, 8)
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: source)
        recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: source, recipe: recipe, identity: identity)
        let observations = SourceObservations(recipe: recipe)
        recipe.color.setEasy({ $0.waterColor = 70; $0.colorRecovery = 40; $0.light = 30; $0.visibility = 70 }, observations: observations)
        recipe.outputFrame = OutputFrame(width: 540, height: 960, mode: .fit)
        let profile = recipe.noiseAnalysis, color = recipe.color
        let item = try await MediaIO.videoItem(url: source, recipe: recipe)
        let preview = AVAssetImageGenerator(asset: AVURLAsset(url: source))
        preview.appliesPreferredTrackTransform = true; preview.videoComposition = item.videoComposition
        preview.maximumSize = CGSize(width: 256, height: 256)
        preview.requestedTimeToleranceBefore = .zero; preview.requestedTimeToleranceAfter = .zero
        let reference = try await preview.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        _ = try await preview.image(at: CMTime(seconds: 0.8, preferredTimescale: 600))
        let repeated = try await preview.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        XCTAssertLessThan(meanRGBDifference(reference, repeated), 0.001)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let formats = try await XCTUnwrap(tracks.first).load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(formats.first)), kCMVideoCodecType_H264)
        let decoded = AVAssetImageGenerator(asset: asset)
        decoded.appliesPreferredTrackTransform = true; decoded.maximumSize = CGSize(width: 256, height: 256)
        decoded.requestedTimeToleranceBefore = .zero; decoded.requestedTimeToleranceAfter = .zero
        let frame = try await decoded.image(at: CMTime(seconds: 0.3, preferredTimescale: 600)).image
        let difference = meanRGBDifference(reference, frame)
        print("TASK05_8BIT mean_rgb_difference=\(difference)")
        XCTAssertLessThan(difference, 0.05)
        XCTAssertGreaterThan(frame.height, frame.width)
        XCTAssertEqual(recipe.noiseAnalysis, profile); XCTAssertEqual(recipe.color, color)
        XCTAssertEqual(try checksum(source), original)
    }

    func testClarityDehazeFullResolutionExportHasNoRectangularDrop() async throws {
        let source = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        let original = try checksum(source)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        recipe.sourceColor = try MediaIO.photoSourceColorDescriptor(url: source)
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: source)
        recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: source, recipe: recipe, identity: identity)
        // Explicit parameters preserve the failing workload independently of Easy calibration.
        let parameters: [Parameter: Double] = [.saturation: 4, .vibrance: 6.4, .redSaturation: 5.6,
            .orangeSaturation: 7.2, .yellowSaturation: 2.4, .redLuminance: -1.6,
            .orangeLuminance: 1.6, .yellowLuminance: 1.6, .greenLuminance: 0.8,
            .aquaLuminance: 0.8, .blueLuminance: -1.6, .shadows: 1.6,
            .contrast: 4, .blacks: -3, .highlights: -2, .dehaze: 10]
        for (parameter, value) in parameters { recipe.color.setEffective(parameter, to: value) }
        for sharpening in [0.0, 40] {
            recipe.detail.sharpening = sharpening
            var decoded: [NSBitmapImageRep] = []
            for clarity in [0.0, 8] {
                recipe.color.setEffective(.clarity, to: clarity)
                let output = folder.appendingPathComponent("s\(Int(sharpening))-c\(Int(clarity)).png")
                try MediaIO.exportPhoto(url: source, to: output, recipe: recipe, format: .png)
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: output)))
                XCTAssertEqual(bitmap.pixelsWide, 1536); XCTAssertEqual(bitmap.pixelsHigh, 2048)
                decoded.append(bitmap)
            }
            var largestDrop = 0.0
            for y in stride(from: 1800, to: 2048, by: 4) {
                for x in stride(from: 0, to: 480, by: 4) {
                    let plain = try XCTUnwrap(decoded[0].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    let combined = try XCTUnwrap(decoded[1].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    largestDrop = max(largestDrop, plain.blueComponent - combined.blueComponent)
                }
            }
            // Clarity +8 permits ~1.2% linear gain change. The old rectangle drops ~0.08 encoded blue.
            print("TASK05_ARTIFACT sharpening=\(sharpening) largest_encoded_blue_drop=\(largestDrop)")
            XCTAssertLessThan(largestDrop, 0.02)
        }
        XCTAssertEqual(try checksum(source), original)
    }

    @MainActor func testAdaptiveWaterGestureFreezeAndProjectReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder.appendingPathComponent("legacy"))
        let model = EditorModel(store: store)
        model.importURLs([fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")])
        XCTAssertEqual(model.draft?.color.underwaterMappingVersion, 3)
        model.beginGesture()
        model.setEasy { $0.waterColor = 30; $0.colorRecovery = 30; $0.light = 30; $0.visibility = 30 }
        for _ in 0..<80 where model.draft?.noiseAnalysis == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(model.draft?.noiseAnalysis?.scene)
        model.setEasy { $0.waterColor = 60; $0.colorRecovery = 60; $0.light = 60; $0.visibility = 60 }
        var fallback = ColorState()
        fallback.setEasy { $0.waterColor = 60; $0.colorRecovery = 60; $0.light = 60; $0.visibility = 60 }
        XCTAssertEqual(model.draft?.color.base, fallback.base)
        XCTAssertEqual(model.draft?.color.waterColorContribution, WaterColorCalibration.evaluate(60, observations: nil))
        model.endGesture()
        let contribution = model.draft?.color.waterColorContribution
        model.setEasy { $0.colorRecovery = 30 }
        XCTAssertEqual(model.draft?.color.waterColorContribution, contribution)
        model.change { $0.color.setEffective(.aquaHue, to: $0.color.effective[.aquaHue] + 5) }
        model.beginGesture(); model.setEasy { $0.waterColor = 30 }; model.endGesture()
        XCTAssertEqual(model.draft?.color.manualDelta[.aquaHue], 5)
        let color = model.draft?.color
        model.undo(); model.redo()
        XCTAssertEqual(model.draft?.color, color)
        let project = folder.appendingPathComponent("Adaptive.defractproject")
        try model.saveProject(to: project)
        let reopened = EditorModel(store: store)
        reopened.openProject(project)
        XCTAssertEqual(reopened.draft?.color, color)
        XCTAssertFalse(reopened.canUndo)
        reopened.beginGesture()
        let other = EditRecipe(sourcePath: fixtures.appendingPathComponent("test_media/photos/P9010603.JPG").path,
                               kind: .photo, mappingVersion: 3)
        reopened.items.append(EditHistory(other))
        reopened.select(other.id)
        reopened.setEasy { $0.waterColor = 60 }
        XCTAssertEqual(reopened.draft?.color.waterColorContribution, WaterColorCalibration.evaluate(60, observations: nil))
        reopened.endGesture()
    }

    @MainActor func testAdaptiveEasyMain10PreviewExport() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let original = try checksum(source)
        var recipe = EditRecipe(sourcePath: source.path, kind: .video, mappingVersion: 3)
        recipe.videoTrim.startSeconds = 0.3; recipe.videoTrim.endSeconds = 1.2
        recipe.sourceColor = try await MediaIO.sourceColorDescriptor(url: source, kind: .video)
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: source)
        recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: source, recipe: recipe, identity: identity)
        let observations = SourceObservations(recipe: recipe)
        recipe.color.setEasy({ $0.waterColor = 40; $0.colorRecovery = 40; $0.light = 30; $0.visibility = 40 }, observations: observations)
        recipe.outputFrame = OutputFrame(width: 540, height: 960, mode: .fit)
        recipe.videoCodec = .hevc
        let item = try await MediaIO.videoItem(url: source, recipe: recipe)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
        generator.videoComposition = item.videoComposition; generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let reference = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        _ = try await generator.image(at: CMTime(seconds: 0.8, preferredTimescale: 600))
        let repeated = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        XCTAssertLessThan(meanRGBDifference(reference, repeated), 0.001)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let formats = try await track.load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        let metadata = CMFormatDescriptionGetExtensions(format) as? [String: Any]
        XCTAssertEqual(metadata?["BitsPerComponent"] as? Int, 10)
        XCTAssertEqual(metadata?["CVImageBufferColorPrimaries"] as? String, "ITU_R_709_2")
        let codes = try decodedTenBitLuma(asset, track: track)
        XCTAssertGreaterThan(Set(codes.map { $0 & 3 }).count, 1)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audio.isEmpty)
        let decoded = AVAssetImageGenerator(asset: asset)
        decoded.appliesPreferredTrackTransform = true; decoded.maximumSize = CGSize(width: 256, height: 256)
        decoded.requestedTimeToleranceBefore = .zero; decoded.requestedTimeToleranceAfter = .zero
        let frame = try await decoded.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image
        let difference = meanRGBDifference(reference, frame)
        print("TASK05_MAIN10 mean_rgb_difference=\(difference)")
        XCTAssertLessThan(difference, 0.05)
        XCTAssertGreaterThan(frame.height, frame.width)
        XCTAssertEqual(try checksum(source), original)
    }

    func testTaggedAndUnknownSourceEvidence() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = try XCTUnwrap(MediaIO.v2Context.createCGImage(
            CIImage(color: CIColor(red: 0.3, green: 0.4, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 24)),
            from: CGRect(x: 0, y: 0, width: 32, height: 24)))
        for tagged in [false, true] {
            let url = folder.appendingPathComponent(tagged ? "tagged.jpg" : "HERO12-10bit-HDR.jpg")
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
            let properties: [String: Any] = tagged ? [
                kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFMake as String: "Test Make", kCGImagePropertyTIFFModel as String: "Test Camera"],
                kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifISOSpeedRatings as String: [400], kCGImagePropertyExifExposureTime as String: 0.01, kCGImagePropertyExifFlash as String: 1, "BodySerialNumber": "do-not-store"],
                kCGImagePropertyGPSDictionary as String: [kCGImagePropertyGPSLatitude as String: 42.123]
            ] : [:]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let descriptor = try MediaIO.photoSourceColorDescriptor(url: url)
            XCTAssertEqual(descriptor.metadata?.origin, .imageIO)
            XCTAssertEqual(descriptor.metadata?.pixelWidth, 32)
            XCTAssertEqual(descriptor.metadata?.pixelHeight, 24)
            XCTAssertEqual(descriptor.metadata?.cameraModel, tagged ? "Test Camera" : nil)
            XCTAssertEqual(descriptor.metadata?.iso, tagged ? 400 : nil)
            XCTAssertEqual(descriptor.metadata?.exposureSeconds, tagged ? 0.01 : nil)
            XCTAssertEqual(descriptor.metadata?.flashFired, tagged ? true : nil)
            let json = String(decoding: try JSONEncoder().encode(descriptor), as: UTF8.self)
            XCTAssertFalse(json.contains("do-not-store"))
            XCTAssertFalse(json.contains("42.123"))
            XCTAssertEqual(descriptor.dynamicRange, .sdr)
        }
    }

    @MainActor func testSourceSnapshotReuseAndStaleProjectWork() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder.appendingPathComponent("legacy"))
        let model = EditorModel(store: store)
        let photo = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        var recipe = EditRecipe(sourcePath: photo.path, kind: .photo)
        recipe.sourceColor = try MediaIO.photoSourceColorDescriptor(url: photo)
        recipe.sourceColor?.metadata = nil // Legacy project without the new optional evidence.
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: photo)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.00321, luminanceSigma: 0.00432,
                                            confidence: 0.8, validTiles: 12, frameCount: 1)
        model.items = [EditHistory(recipe)]
        model.select(recipe.id)
        let project = folder.appendingPathComponent("Snapshot.defractproject")
        try model.saveProject(to: project)
        model.newProject()
        model.openProject(project)
        XCTAssertNil(model.draft?.sourceColor?.metadata)
        model.beginGesture()
        for value in 1...20 { model.change { $0.color.setEasy { $0.waterColor = Double(value) } } }
        model.endGesture()
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(model.draft?.noiseAnalysis, recipe.noiseAnalysis)
        XCTAssertEqual(SourceObservations(recipe: try XCTUnwrap(model.draft)).analysis, recipe.noiseAnalysis)
        XCTAssertNil(SourceObservations(recipe: try XCTUnwrap(model.draft)).scene)
        var other = EditRecipe(sourcePath: fixtures.appendingPathComponent("test_media/photos/P7310233.JPG").path, kind: .photo)
        let otherIdentity = try SourceNoiseAnalysis.identity(recipe: other, url: URL(fileURLWithPath: other.sourcePath))
        other.noiseAnalysis = NoiseAnalysis(identity: otherIdentity, chromaSigma: 0.00456, luminanceSigma: 0.00567,
                                           confidence: 0.7, validTiles: 12, frameCount: 1)
        model.items[0].setNoiseAnalysis(nil)
        model.items.append(EditHistory(other))
        model.select(recipe.id)
        model.select(other.id)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(model.selectedID, other.id)
        XCTAssertEqual(model.draft?.noiseAnalysis, other.noiseAnalysis)
        try model.saveProject(to: project)
        model.newProject()
        model.importURLs([fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")])
        try model.saveProject(to: project)
        model.newProject()
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNil(model.draft)
        XCTAssertNil(model.player)
        XCTAssertNil(model.image)
        XCTAssertNil(model.error)
    }

    private var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func checksum(_ url: URL) throws -> SHA256.Digest {
        SHA256.hash(data: try Data(contentsOf: url))
    }

    private func decodedTenBitLuma(_ asset: AVURLAsset, track: AVAssetTrack) throws -> [UInt16] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
        ])
        reader.add(output)
        guard reader.startReading(), let sample = output.copyNextSampleBuffer(),
              let buffer = CMSampleBufferGetImageBuffer(sample) else {
            throw NSError(domain: "EditorTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "10-bit frame could not be decoded"])
        }
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_420YpCbCr10BiPlanarFullRange)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) / 2
        let plane = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt16.self)
        var codes: [UInt16] = []
        for y in stride(from: height / 8, to: height * 7 / 8, by: max(1, height / 48)) {
            for x in stride(from: width / 8, to: width * 7 / 8, by: max(1, width / 48)) {
                codes.append(plane[y * rowStride + x] >> 6)
            }
        }
        return codes
    }

    private func meanRGBDifference(_ first: CGImage, _ second: CGImage) -> Double {
        let a = NSBitmapImageRep(cgImage: first)
        let b = NSBitmapImageRep(cgImage: second)
        var total = 0.0
        for y in 1...8 {
            for x in 1...8 {
                let ca = a.colorAt(x: x * (a.pixelsWide - 1) / 9, y: y * (a.pixelsHigh - 1) / 9)!.usingColorSpace(.deviceRGB)!
                let cb = b.colorAt(x: x * (b.pixelsWide - 1) / 9, y: y * (b.pixelsHigh - 1) / 9)!.usingColorSpace(.deviceRGB)!
                total += abs(ca.redComponent - cb.redComponent)
                    + abs(ca.greenComponent - cb.greenComponent)
                    + abs(ca.blueComponent - cb.blueComponent)
            }
        }
        return total / (64 * 3)
    }

    func testRenderOnlyTimingSmoke() async throws {
        let url = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1080, height: 1920)
        let frame = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        let source = CIImage(cgImage: frame)
        let destination = CGColorSpace(name: CGColorSpace.sRGB)!
        var recipe = EditRecipe(sourcePath: url.path, kind: .video)
        recipe.color = ColorState()
        recipe.color.setEasy { $0.waterColor = 50; $0.colorRecovery = 40 }
        recipe.color.setEffective(.exposure, to: 0.25)
        var mask = EditMask(name: "Water", kind: .radial)
        mask.adjustment[.exposure] = 0.3
        recipe.masks = [mask]
        let context = MediaIO.context(for: recipe)
        func measure(_ label: String, recipe: EditRecipe) {
            var times: [Double] = []
            for iteration in 0..<8 {
                let start = CFAbsoluteTimeGetCurrent()
                let plan = RenderPlan(recipe: recipe)
                let output = plan.applyOutputFrame(plan.grade(source))
                let rendered = plan.version >= 6 ? CoreRenderer.ditherV6(output, bits: 10, video: true) : output
                let result = context.createCGImage(rendered, from: rendered.extent, format: .RGBA8, colorSpace: destination)
                XCTAssertNotNil(result)
                if iteration >= 2 { times.append((CFAbsoluteTimeGetCurrent() - start) * 1000) }
            }
            let sorted = times.sorted()
            print("CP6_RENDER \(label) \(frame.width)x\(frame.height) iterations=\(sorted.count) median_ms=\(sorted[sorted.count / 2]) p95_ms=\(sorted.last!)")
        }
        recipe.schemaVersion = 3
        recipe.rendererVersion = 3
        measure("v3", recipe: recipe)
        recipe.schemaVersion = 4
        recipe.rendererVersion = 4
        measure("v4_no_analysis", recipe: recipe)
        let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: url)
        recipe.noiseAnalysis = NoiseAnalysis(identity: identity, chromaSigma: 0.015, luminanceSigma: 0.012,
                                            confidence: 1, validTiles: 16, frameCount: 3)
        measure("v4_auto", recipe: recipe)
        recipe.detail.autoProtection = false
        recipe.detail.colorNoise = 60
        recipe.detail.luminanceNoise = 25
        measure("v4_manual", recipe: recipe)
        recipe.schemaVersion = 5
        recipe.rendererVersion = 5
        recipe.color = ColorState(mappingVersion: 2)
        recipe.color.setEasy { $0.waterColor = 50; $0.colorRecovery = 40 }
        recipe.color.setEffective(.exposure, to: 0.25)
        recipe.detail.autoProtection = true
        recipe.detail.colorNoise = 0
        recipe.detail.luminanceNoise = 0
        let v5Identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: url)
        recipe.noiseAnalysis = NoiseAnalysis(identity: v5Identity, chromaSigma: 0.015, luminanceSigma: 0.012,
                                            confidence: 1, validTiles: 16, frameCount: 3,
                                            water: WaterAnalysis(red: 0.12, green: 0.25, blue: 0.34,
                                                                 confidence: 0.8, samples: 150, frameCount: 3))
        measure("v5_neutral", recipe: recipe)
        recipe.color.setEasy { $0.visibility = 50 }
        measure("v5_mild", recipe: recipe)
        recipe.color.setEasy { $0.visibility = 0 }
        recipe.color.setEffective(.clarity, to: 60)
        recipe.color.setEffective(.dehaze, to: 50)
        measure("v5_strong", recipe: recipe)
        recipe.detail.autoProtection = false
        recipe.detail.colorNoise = 60
        recipe.detail.luminanceNoise = 25
        measure("v5_combined_noise", recipe: recipe)
        recipe.schemaVersion = 6
        recipe.rendererVersion = 6
        recipe.color.setEffective(.clarity, to: 0)
        recipe.color.setEffective(.dehaze, to: 0)
        recipe.detail.autoProtection = true
        recipe.detail.colorNoise = 0
        recipe.detail.luminanceNoise = 0
        measure("v6_neutral_output", recipe: recipe)
        recipe.detail.sharpening = 60
        measure("v6_sharpened_output", recipe: recipe)
        recipe.detail.sharpening = 0
        recipe.color.setEasy { $0.visibility = 50 }
        measure("v6_visibility", recipe: recipe)
        recipe.color.setEasy { $0.visibility = 0 }
        recipe.color.setEffective(.clarity, to: 60)
        recipe.color.setEffective(.dehaze, to: 50)
        recipe.detail.autoProtection = false
        recipe.detail.colorNoise = 60
        recipe.detail.luminanceNoise = 25
        recipe.detail.sharpening = 60
        measure("v6_demanding", recipe: recipe)
        recipe.noiseAnalysis = nil
        recipe.detail = TechnicalDetail()
        recipe.schemaVersion = 5
        recipe.rendererVersion = 5
        measure("v5_no_analysis", recipe: recipe)
        recipe.schemaVersion = 6
        recipe.rendererVersion = 6
        measure("v6_no_analysis_output", recipe: recipe)
        recipe.detail.sharpening = 60
        measure("v6_no_analysis_sharpened", recipe: recipe)
    }

    func testSourceColorDescriptorsUseMediaMetadata() async throws {
        let tenBit = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let eightBit = fixtures.appendingPathComponent("test_media/videos/GX011123.MP4")
        let photo = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        let high = try await MediaIO.sourceColorDescriptor(url: tenBit, kind: .video)
        let standard = try await MediaIO.sourceColorDescriptor(url: eightBit, kind: .video)
        let still = try await MediaIO.sourceColorDescriptor(url: photo, kind: .photo)
        XCTAssertEqual(high.sourceBitDepth, 10)
        XCTAssertEqual(standard.sourceBitDepth, 8)
        XCTAssertEqual(high.dynamicRange, .sdr)
        XCTAssertEqual(standard.dynamicRange, .sdr)
        XCTAssertNotNil(high.primaries)
        XCTAssertNotNil(still.profile)
        XCTAssertEqual(high.metadata?.origin, .coreMediaFormatDescription)
        XCTAssertTrue(["hvc1", "hev1"].contains(high.metadata?.format ?? ""))
        XCTAssertEqual(high.metadata?.pixelWidth, 5312)
        XCTAssertEqual(high.metadata?.pixelHeight, 2988)
        XCTAssertNil(high.metadata?.cameraModel)
        XCTAssertEqual(still.metadata?.origin, .imageIO)
    }

    func testV6PhotoSRGBConversionAndEncodedDither() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let p3Image = CIImage(bitmapData: [Float](repeating: 0.0, count: 32 * 32 * 4)
            .enumerated().map { index, _ in [Float(0.83), 0.27, 0.12, 1][index % 4] }
            .withUnsafeBytes { Data($0) }, bytesPerRow: 32 * 16,
            size: CGSize(width: 32, height: 32), format: .RGBAf, colorSpace: p3)
        let p3Source = folder.appendingPathComponent("p3.png")
        try MediaIO.v2Context.writePNGRepresentation(of: p3Image, to: p3Source, format: .RGBA16,
                                                     colorSpace: p3)
        let expectedSource = try MediaIO.photoImage(url: p3Source)
        let expected = try XCTUnwrap(MediaIO.v2Context.createCGImage(expectedSource, from: expectedSource.extent,
                                                                     format: .RGBA8, colorSpace: srgb))
        var recipe = EditRecipe(sourcePath: p3Source.path, kind: .photo)
        let p3Output = folder.appendingPathComponent("p3-out.png")
        try MediaIO.exportPhoto(url: p3Source, to: p3Output, recipe: recipe, format: .png)
        let p3Export = try XCTUnwrap(CGImageSourceCreateWithURL(p3Output as CFURL, nil))
        let actual = try XCTUnwrap(CGImageSourceCreateImageAtIndex(p3Export, 0, nil))
        XCTAssertEqual(actual.colorSpace?.name, srgb.name)
        XCTAssertLessThan(meanRGBDifference(expected, actual), 0.008)

        let halfCode = (120.5 / 255 + 0.055) / 1.055
        let linear = Float(pow(halfCode, 2.4))
        let linearSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let ramp = CIImage(bitmapData: [Float](repeating: 0.0, count: 256 * 128 * 4)
            .enumerated().map { index, _ in index % 4 == 3 ? 1 : linear }
            .withUnsafeBytes { Data($0) }, bytesPerRow: 256 * 16,
            size: CGSize(width: 256, height: 128), format: .RGBAf, colorSpace: linearSpace)
        let rampSource = folder.appendingPathComponent("ramp16.png")
        try MediaIO.v2Context.writePNGRepresentation(of: ramp, to: rampSource, format: .RGBA16,
                                                     colorSpace: srgb)
        recipe.sourcePath = rampSource.path
        let dithered = folder.appendingPathComponent("ramp-v6.png")
        try MediaIO.exportPhoto(url: rampSource, to: dithered, recipe: recipe, format: .png)
        recipe.schemaVersion = 5; recipe.rendererVersion = 5
        let legacy = folder.appendingPathComponent("ramp-v5.png")
        try MediaIO.exportPhoto(url: rampSource, to: legacy, recipe: recipe, format: .png)
        func codes(_ url: URL) throws -> Set<UInt8> {
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.bitsPerComponent, 8)
            let bytes = Array(try XCTUnwrap(image.dataProvider?.data) as Data)
            return Set(stride(from: 1, to: bytes.count, by: max(1, image.bitsPerPixel / 8)).map { bytes[$0] })
        }
        let legacyCodes = try codes(legacy), ditherCodes = try codes(dithered)
        print("CP6_PNG_DITHER legacy_codes=\(legacyCodes.sorted()) v6_codes=\(ditherCodes.sorted())")
        XCTAssertGreaterThan(ditherCodes.count, legacyCodes.count)
    }

    func testSourceNoiseAnalysisOnSuppliedPhotoAndGoPro() async throws {
        for (path, kind) in [("test_media/photos/P8110319.JPG", MediaKind.photo),
                             ("test_media/photos/P7310233.JPG", MediaKind.photo),
                             ("test_media/videos/GX011247.MP4", MediaKind.video)] {
            let url = fixtures.appendingPathComponent(path)
            var recipe = EditRecipe(sourcePath: url.path, kind: kind)
            let metadataStart = CFAbsoluteTimeGetCurrent()
            recipe.sourceColor = try await MediaIO.sourceColorDescriptor(url: url, kind: kind)
            let metadataMS = (CFAbsoluteTimeGetCurrent() - metadataStart) * 1000
            let identity = try SourceNoiseAnalysis.identity(recipe: recipe, url: url)
            let analysisStart = CFAbsoluteTimeGetCurrent()
            let result = try await SourceNoiseAnalysis.analyze(url: url, recipe: recipe, identity: identity)
            print("TASK02_COST \(path) metadata_ms=\(metadataMS) analysis_ms=\((CFAbsoluteTimeGetCurrent() - analysisStart) * 1000) analysis_bitmap_bits=\(String(describing: result.analysisBitmapBitsPerComponent)) source_bits=\(String(describing: recipe.sourceColor?.sourceBitDepth))")
            if kind == .photo { XCTAssertNil(result.analysisBitmapBitsPerComponent) }
            else { XCTAssertGreaterThan(try XCTUnwrap(result.analysisBitmapBitsPerComponent), 0) }
            XCTAssertEqual(result.identity, identity)
            XCTAssertEqual(result.frameCount, kind == .photo ? 1 : 3)
            XCTAssertGreaterThanOrEqual(result.validTiles, 5)
            XCTAssertGreaterThan(result.confidence, 0)
            XCTAssertTrue(result.chromaSigma.isFinite && result.luminanceSigma.isFinite)
            XCTAssertTrue((0...1).contains(result.confidence))
            XCTAssertEqual(result.scene?.version, 2)
            XCTAssertEqual(result.scene?.frameCount, result.frameCount)
            print("TASK03_SCENE \(path) \(String(describing: result.scene))")
            if path.hasSuffix("P8110319.JPG") {
                var flagged = recipe
                flagged.sourceColor?.dynamicRange = .hlg
                let flaggedIdentity = try SourceNoiseAnalysis.identity(recipe: flagged, url: url)
                let declined = try await SourceNoiseAnalysis.analyze(url: url, recipe: flagged, identity: flaggedIdentity)
                XCTAssertNil(declined.scene) // Contradictory HDR evidence is not a verified SDR scene profile.
            }
            print("CP4_ANALYSIS \(path) chroma=\(result.chromaSigma) luma=\(result.luminanceSigma) confidence=\(result.confidence) tiles=\(result.validTiles) frames=\(result.frameCount)")
            print("CP5_WATER \(path) rgb=\(String(describing: result.water.map { [$0.red, $0.green, $0.blue] })) confidence=\(result.water?.confidence ?? 0) samples=\(result.water?.samples ?? 0) frames=\(result.water?.frameCount ?? 0)")
        }
    }

    @MainActor func testImportedPhotoAndVideoInterpretationPersists() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder)
        let model = EditorModel(store: store)
        let photo = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        let video = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        model.importURLs([photo, video])
        let photoRecipe = try XCTUnwrap(model.items.first { $0.current.sourcePath == photo.path }?.current)
        XCTAssertEqual(photoRecipe.rendererVersion, 6)
        XCTAssertEqual(photoRecipe.sourceColor?.dynamicRange, .sdr)
        for _ in 0..<50 {
            if model.items.first(where: { $0.current.sourcePath == video.path })?.current.sourceColor != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let videoRecipe = try XCTUnwrap(model.items.first { $0.current.sourcePath == video.path }?.current)
        XCTAssertEqual(videoRecipe.rendererVersion, 6)
        XCTAssertEqual(videoRecipe.sourceColor?.sourceBitDepth, 10)
        XCTAssertEqual(videoRecipe.sourceColor?.dynamicRange, .sdr)
        for _ in 0..<80 {
            if model.items.first(where: { $0.current.id == videoRecipe.id })?.current.noiseAnalysis != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let analyzedVideo = try XCTUnwrap(model.items.first(where: { $0.current.id == videoRecipe.id })?.current.noiseAnalysis)
        XCTAssertEqual(analyzedVideo.frameCount, 3)
        model.select(photoRecipe.id)
        for _ in 0..<80 {
            if model.items.first(where: { $0.current.id == photoRecipe.id })?.current.noiseAnalysis != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let analyzedPhoto = try XCTUnwrap(model.items.first(where: { $0.current.id == photoRecipe.id })?.current.noiseAnalysis)
        XCTAssertEqual(analyzedPhoto.frameCount, 1)
        let project = folder.appendingPathComponent("Sources.defractproject")
        try model.saveProject(to: project)
        let reopened = EditorModel(store: store)
        reopened.openProject(project)
        XCTAssertEqual(reopened.items.first { $0.current.id == photoRecipe.id }?.current.sourceColor, photoRecipe.sourceColor)
        XCTAssertEqual(reopened.items.first { $0.current.id == videoRecipe.id }?.current.sourceColor, videoRecipe.sourceColor)
        XCTAssertEqual(reopened.items.first { $0.current.id == photoRecipe.id }?.current.noiseAnalysis, analyzedPhoto)
        XCTAssertEqual(reopened.items.first { $0.current.id == videoRecipe.id }?.current.noiseAnalysis, analyzedVideo)
    }

    func testNeutralV2PhotoMatchesLegacySDRBaseline() throws {
        let source = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        var current = EditRecipe(sourcePath: source.path, kind: .photo)
        current.schemaVersion = 2
        current.rendererVersion = 2
        var legacy = current
        legacy.schemaVersion = 1
        legacy.rendererVersion = nil
        let v2 = try MediaIO.photoPreviewCGImage(url: source, recipe: current)
        let v1 = try MediaIO.photoPreviewCGImage(url: source, recipe: legacy)
        XCTAssertEqual(v2.width, v1.width)
        XCTAssertEqual(v2.height, v1.height)
        // V1's untagged device-RGB preview and V2's tagged sRGB preview can
        // display-convert differently; compare their encoded pixel codes here.
        let a = NSBitmapImageRep(cgImage: v1)
        let b = NSBitmapImageRep(cgImage: v2)
        var difference = 0.0
        for y in 1...8 {
            for x in 1...8 {
                let first = try XCTUnwrap(a.colorAt(x: x * (a.pixelsWide - 1) / 9, y: y * (a.pixelsHigh - 1) / 9))
                let second = try XCTUnwrap(b.colorAt(x: x * (b.pixelsWide - 1) / 9, y: y * (b.pixelsHigh - 1) / 9))
                difference += abs(first.redComponent - second.redComponent)
                    + abs(first.greenComponent - second.greenComponent)
                    + abs(first.blueComponent - second.blueComponent)
            }
        }
        XCTAssertLessThan(difference / (64 * 3), 0.001)
    }

    func testPhotoGradeAndExportPreserveOriginal() async throws {
        let source = fixtures.appendingPathComponent("test_media/photos/P8110319.JPG")
        let before = try checksum(source)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: output) }
        var color = ColorState(mappingVersion: 2)
        color.setEasy { $0.waterColor = 50; $0.colorRecovery = 40; $0.light = 20; $0.visibility = 40 }
        color.setEffective(.aquaHue, to: 20)
        var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        recipe.color = color
        recipe.detail.sharpening = 30
        let photoIdentity = try SourceNoiseAnalysis.identity(recipe: recipe, url: source)
        recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: source, recipe: recipe, identity: photoIdentity)
        recipe.geometry.aspect = .fourFive
        let preview = try MediaIO.photoPreview(url: source, recipe: recipe)
        XCTAssertEqual(Int(preview.size.width), 1350)
        try MediaIO.exportPhoto(url: source, to: output, recipe: recipe)
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(image), 1)
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth as String] as? Int, 1536)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight as String] as? Int, 1920)
        let previewCG = try XCTUnwrap(preview.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let exportedCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(image, 0, nil))
        XCTAssertLessThan(meanRGBDifference(previewCG, exportedCG), 0.12)
        XCTAssertEqual(try checksum(source), before)
    }

    func testExportOptionsPNGOverwriteAndValidation() throws {
        let source = fixtures.appendingPathComponent("test_media/photos/IMG_3635.jpeg")
        let before = try checksum(source)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        var options = ExportOptions(recipe: recipe, sourceSize: CGSize(width: 1536, height: 2048))
        options.folder = folder
        options.preset = .instagram
        options.aspect = .fourFive
        options.updateSuggestedSize(sourceSize: CGSize(width: 1536, height: 2048), kind: .photo)
        XCTAssertEqual([options.width, options.height], [1080, 1350])
        options.photoFormat = .png
        let output = try options.destination(kind: .photo)
        recipe.outputFrame = options.outputFrame
        try MediaIO.exportPhoto(url: source, to: output, recipe: recipe, format: .png)
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth as String] as? Int, 1080)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight as String] as? Int, 1350)
        let first = try checksum(output)
        XCTAssertThrowsError(try MediaIO.exportPhoto(url: source, to: output, recipe: recipe, format: .png))
        XCTAssertEqual(try checksum(output), first)
        recipe.color.setEffective(.exposure, to: 0.3)
        try MediaIO.exportPhoto(url: source, to: output, recipe: recipe, format: .png, overwrite: true)
        XCTAssertNotEqual(try checksum(output), first)
        options.name = "../unsafe"
        XCTAssertThrowsError(try options.destination(kind: .photo))
        XCTAssertEqual(try checksum(source), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [output.lastPathComponent])
    }

    func testReefPNGPortraitAndAlphaExport() throws {
        let source = fixtures.appendingPathComponent("test_media/photos/image.png")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw XCTSkip("Optional local reef PNG fixture is absent")
        }
        let before = try checksum(source)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: output) }
        let recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        let preview = try MediaIO.photoPreviewCGImage(url: source, recipe: recipe)
        XCTAssertEqual(preview.width, 638)
        XCTAssertEqual(preview.height, 1130)
        try MediaIO.exportPhoto(url: source, to: output, recipe: recipe, format: .png)
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let rendered = try XCTUnwrap(CGImageSourceCreateImageAtIndex(image, 0, nil))
        XCTAssertEqual(rendered.width, 638)
        XCTAssertEqual(rendered.height, 1130)
        XCTAssertNotEqual(rendered.alphaInfo, .none)
        XCTAssertEqual(try checksum(source), before)
    }

    @MainActor func testModelPhotoExportPersistsCompletedState() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder.appendingPathComponent("projects"))
        let source = fixtures.appendingPathComponent("test_media/photos/IMG_3635.jpeg")
        let model = EditorModel(store: store)
        model.importURLs([source])
        model.change { $0.color.setEffective(.exposure, to: 0.4) }
        XCTAssertTrue(model.hasUnexportedEdits)
        var options = ExportOptions(recipe: try XCTUnwrap(model.draft), sourceSize: CGSize(width: 1536, height: 2048))
        options.folder = folder
        options.width = 600
        options.height = 800
        try model.startExport(options, overwrite: false)
        for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(model.busy)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.exportProgress, 1)
        XCTAssertFalse(model.hasUnexportedEdits)
        let output = try XCTUnwrap(model.lastExportURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let reopened = EditorModel(store: store)
        XCTAssertFalse(reopened.hasUnexportedEdits)
    }

    func testCancelledVideoExportLeavesNoOutput() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("cancelled.mp4")
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.outputFrame = OutputFrame(width: 1080, height: 1920, mode: .fit)
        let work = Task { try await MediaIO.exportVideo(url: source, to: output, recipe: recipe) }
        try await Task.sleep(for: .milliseconds(100))
        work.cancel()
        do {
            try await work.value
            XCTFail("Export unexpectedly completed after cancellation")
        } catch { XCTAssertTrue(error is CancellationError || (error as NSError).code == NSUserCancelledError) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    func testMain10PortraitVideoGradeAndExport() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let before = try checksum(source)
        let input = AVURLAsset(url: source)
        let inputTracks = try await input.loadTracks(withMediaType: .video)
        let inputVideo = try XCTUnwrap(inputTracks.first)
        let inputAudio = try await input.loadTracks(withMediaType: .audio)
        XCTAssertFalse(inputAudio.isEmpty)
        let sourceAudioFormats = try await inputAudio[0].load(.formatDescriptions)
        let sourceAudioFormat = try XCTUnwrap(sourceAudioFormats.first)
        XCTAssertEqual(CMAudioFormatDescriptionGetStreamBasicDescription(sourceAudioFormat)?.pointee.mChannelsPerFrame, 2)
        let inputTransform = try await inputVideo.load(.preferredTransform)
        XCTAssertGreaterThan(abs(inputTransform.b), 0.9)
        let formats = try await inputVideo.load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        let codec = CMFormatDescriptionGetMediaSubType(format)
        XCTAssertTrue(codec == 0x68766331 || codec == 0x68657631)
        let sourceMetadata = CMFormatDescriptionGetExtensions(format) as? [String: Any]
        XCTAssertEqual(sourceMetadata?["BitsPerComponent"] as? Int, 10)
        XCTAssertEqual(sourceMetadata?["CVImageBufferColorPrimaries"] as? String, "ITU_R_709_2")
        XCTAssertEqual(sourceMetadata?["CVImageBufferTransferFunction"] as? String, "ITU_R_709_2")
        XCTAssertEqual(sourceMetadata?["CVImageBufferYCbCrMatrix"] as? String, "ITU_R_709_2")
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.color.setEffective(.exposure, to: 0.25)
        recipe.color.setEffective(.saturation, to: 12)
        recipe.color.setEffective(.clarity, to: 25)
        recipe.color.setEffective(.dehaze, to: 20)
        recipe.detail.colorNoise = 60
        recipe.detail.luminanceNoise = 25
        recipe.detail.sharpening = 25
        recipe.videoTrim.startSeconds = 0.3
        recipe.videoTrim.endSeconds = 2.5
        recipe.geometry.aspect = .fourFive
        var gradient = EditMask(name: "Water", kind: .linear)
        gradient.adjustment[.exposure] = 0.3
        recipe.masks.append(gradient)
        let videoIdentity = try SourceNoiseAnalysis.identity(recipe: recipe, url: source)
        recipe.noiseAnalysis = try await SourceNoiseAnalysis.analyze(url: source, recipe: recipe, identity: videoIdentity)
        let item = try await MediaIO.videoItem(url: source, recipe: recipe)
        XCTAssertNotNil(item.videoComposition)
        print("GX011247 composition size: \(String(describing: item.videoComposition?.renderSize))")
        let generator = AVAssetImageGenerator(asset: input)
        generator.videoComposition = item.videoComposition
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 128, height: 128)
        let previewFrame = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        XCTAssertGreaterThan(previewFrame.height, previewFrame.width)
        _ = try await generator.image(at: CMTime(seconds: 1.5, preferredTimescale: 600)).image
        let repeatedFrame = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        XCTAssertLessThan(meanRGBDifference(previewFrame, repeatedFrame), 0.001)
        try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
        let exported = AVURLAsset(url: output)
        let outputDuration = try await exported.load(.duration).seconds
        XCTAssertEqual(outputDuration, 2.2, accuracy: 0.12)
        let outputTracks = try await exported.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(outputTracks.first)
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let display = CGRect(origin: .zero, size: size).applying(transform).standardized
        XCTAssertGreaterThan(display.height, display.width)
        XCTAssertEqual(display.height / display.width, 1.25, accuracy: 0.03)
        let exportedFormats = try await track.load(.formatDescriptions)
        let exportedFormat = try XCTUnwrap(exportedFormats.first)
        let outputMetadata = CMFormatDescriptionGetExtensions(exportedFormat) as? [String: Any]
        print("CP6_H264 depth=\(String(describing: outputMetadata?["BitsPerComponent"])) fullRange=\(String(describing: outputMetadata?["FullRangeVideo"]))")
        XCTAssertEqual(outputMetadata?["CVImageBufferColorPrimaries"] as? String, "ITU_R_709_2")
        XCTAssertEqual(outputMetadata?["CVImageBufferTransferFunction"] as? String, "ITU_R_709_2")
        XCTAssertEqual(outputMetadata?["CVImageBufferYCbCrMatrix"] as? String, "ITU_R_709_2")
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(exportedFormat), 0x61766331)
        let outputGenerator = AVAssetImageGenerator(asset: exported)
        outputGenerator.appliesPreferredTrackTransform = true
        outputGenerator.maximumSize = CGSize(width: 128, height: 128)
        let outputFrame = try await outputGenerator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image
        let difference = meanRGBDifference(previewFrame, outputFrame)
        print("GX011247 preview/export mean RGB difference: \(difference)")
        XCTAssertLessThan(difference, 0.15)
        let outputAudio = try await exported.loadTracks(withMediaType: .audio)
        XCTAssertFalse(outputAudio.isEmpty)
        let outputAudioFormats = try await outputAudio[0].load(.formatDescriptions)
        let outputAudioFormat = try XCTUnwrap(outputAudioFormats.first)
        XCTAssertEqual(CMAudioFormatDescriptionGetStreamBasicDescription(outputAudioFormat)?.pointee.mChannelsPerFrame, 2)
        XCTAssertEqual(try checksum(source), before)
    }

    func testV6NeutralMain10DecodedColorAgainstSource() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let originalHash = try checksum(source)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.videoCodec = .hevc
        recipe.outputFrame = OutputFrame(width: 540, height: 960, mode: .fit)
        recipe.videoTrim.endSeconds = 0.6
        try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
        let inputGenerator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
        inputGenerator.appliesPreferredTrackTransform = true
        inputGenerator.maximumSize = CGSize(width: 256, height: 256)
        let sourceFrame = try await inputGenerator.image(at: CMTime(seconds: 0.3, preferredTimescale: 600)).image
        let outputGenerator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
        outputGenerator.appliesPreferredTrackTransform = true
        outputGenerator.maximumSize = CGSize(width: 256, height: 256)
        let exportedFrame = try await outputGenerator.image(at: CMTime(seconds: 0.3, preferredTimescale: 600)).image
        let difference = meanRGBDifference(sourceFrame, exportedFrame)
        print("CP6_NEUTRAL_SOURCE_EXPORT mean_rgb_difference=\(difference)")
        XCTAssertLessThan(difference, 0.05)
        XCTAssertEqual(try checksum(source), originalHash)
    }

    func testVisionForegroundTrial() throws {
        for name in ["P8110319.JPG", "B663700C-50E6-4C26-B95F-25C7E5F271E9.JPG"] {
            let source = fixtures.appendingPathComponent("test_media/photos/" + name)
            let data = try VisionMask.foregroundPNG(url: source)
            XCTAssertGreaterThan(data.count, 1000)
            var mask = EditMask(name: "Subject", kind: .subject)
            mask.mattePNG = data
            mask.strokes.append(BrushStroke(operation: .erase, points: [NormalizedPoint(0.5, 0.5)], size: 0.1, feather: 0.5))
            let restored = try JSONDecoder().decode(EditMask.self, from: JSONEncoder().encode(mask))
            XCTAssertEqual(restored.strokes, mask.strokes)
            XCTAssertEqual(restored.mattePNG, data)
            if name == "P8110319.JPG" {
                var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
                let neutral = try MediaIO.photoPreviewCGImage(url: source, recipe: recipe)
                mask.adjustment[.exposure] = 0.8
                recipe.masks.append(mask)
                let graded = try MediaIO.photoPreviewCGImage(url: source, recipe: recipe)
                XCTAssertGreaterThan(meanRGBDifference(neutral, graded), 0.0005)
            }
            print("Vision \(name): saved \(data.count) bytes of source-aligned matte")
        }
    }

    func testWhiteBalanceControlsChangeRealPhoto() throws {
        let source = fixtures.appendingPathComponent("test_media/photos/IMG_3635.jpeg")
        let recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        let neutral = try MediaIO.photoPreviewCGImage(url: source, recipe: recipe)
        for parameter in [Parameter.temperature, .tint] {
            var editedRecipe = recipe
            editedRecipe.color.setEffective(parameter, to: 50)
            let edited = try MediaIO.photoPreviewCGImage(url: source, recipe: editedRecipe)
            XCTAssertGreaterThan(meanRGBDifference(neutral, edited), 0.001, "\(parameter) had no visible effect")
        }
    }

    func testOpposingGoProRotationsExportUpright() async throws {
        // AVFoundation's preferredTransform.b sign is opposite ffprobe's display-rotation label.
        for (name, expectedSign) in [("GX011123.MP4", -1.0), ("GX011176.MP4", 1.0)] {
            let source = fixtures.appendingPathComponent("test_media/videos/" + name)
            let before = try checksum(source)
            let asset = AVURLAsset(url: source)
            let inputTracks = try await asset.loadTracks(withMediaType: .video)
            let inputTrack = try XCTUnwrap(inputTracks.first)
            let inputTransform = try await inputTrack.load(.preferredTransform)
            XCTAssertEqual(inputTransform.b.sign == .plus ? 1 : -1, Int(expectedSign))
            var recipe = EditRecipe(sourcePath: source.path, kind: .video)
            recipe.color.setEasy { $0.waterColor = 50 }
            recipe.geometry.aspect = .nineSixteen
            var gradient = EditMask(name: "Water", kind: .radial)
            gradient.adjustment[.exposure] = 0.4
            recipe.masks.append(gradient)
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            defer { try? FileManager.default.removeItem(at: output) }
            try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
            let exported = AVURLAsset(url: output)
            let outputTracks = try await exported.loadTracks(withMediaType: .video)
            let outputTrack = try XCTUnwrap(outputTracks.first)
            let size = try await outputTrack.load(.naturalSize)
            let transform = try await outputTrack.load(.preferredTransform)
            let display = CGRect(origin: .zero, size: size).applying(transform).standardized
            XCTAssertGreaterThan(display.height, display.width, name)
            XCTAssertEqual(display.height / display.width, 16.0 / 9, accuracy: 0.03, name)
            let audio = try await exported.loadTracks(withMediaType: .audio)
            XCTAssertFalse(audio.isEmpty, name)
            XCTAssertEqual(try checksum(source), before)
        }
    }

    @MainActor func testModelBrushStrokeAutosaveUndoAndReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProjectStore(directory: directory)
        let source = fixtures.appendingPathComponent("test_media/photos/P7310233.JPG")
        let model = EditorModel(store: store)
        model.importURLs([source])
        XCTAssertEqual(model.items.count, 1)
        model.addMask(.brush)
        model.updateMask { $0.adjustment[.exposure] = 0.4 }
        model.beginStroke(at: NormalizedPoint(0.4, 0.5))
        model.extendStroke(to: NormalizedPoint(0.5, 0.5))
        model.endStroke()
        XCTAssertEqual(model.items[0].undoStack.count, 3)
        XCTAssertEqual(model.draft?.masks[0].strokes[0].points.count, 2)
        let project = directory.appendingPathComponent("Brush.defractproject")
        try model.saveProject(to: project)
        let reopened = EditorModel(store: store)
        reopened.openProject(project)
        XCTAssertEqual(reopened.draft?.masks[0].strokes[0].points.count, 2)
        XCTAssertEqual(reopened.draft?.masks[0].adjustment[.exposure], 0.4)
        XCTAssertFalse(reopened.canUndo)
        XCTAssertFalse(reopened.canRedo)
    }

    func testVideoQuarterTurnProducesLandscapeOutput() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.geometry.rotateQuarterTurns = 1
        recipe.videoCodec = .hevc
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let display = CGRect(origin: .zero, size: size).applying(transform).standardized
        XCTAssertGreaterThan(display.width, display.height)
        XCTAssertEqual(display.width / display.height, 16.0 / 9, accuracy: 0.03)
        let formats = try await track.load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        let codec = CMFormatDescriptionGetMediaSubType(format)
        XCTAssertTrue(codec == 0x68766331 || codec == 0x68657631)
        let metadata = CMFormatDescriptionGetExtensions(format) as? [String: Any]
        print("CP6_HEVC subtype=\(codec) depth=\(String(describing: metadata?["BitsPerComponent"])) matrix=\(String(describing: metadata?["CVImageBufferYCbCrMatrix"])) fullRange=\(String(describing: metadata?["FullRangeVideo"]))")
        XCTAssertEqual(codec, 0x68766331)
        XCTAssertEqual(metadata?["BitsPerComponent"] as? Int, 10)
        let original = AVURLAsset(url: source)
        let originalTracks = try await original.loadTracks(withMediaType: .video)
        let originalTrack = try XCTUnwrap(originalTracks.first)
        let sourceCodes = try decodedTenBitLuma(original, track: originalTrack)
        let outputCodes = try decodedTenBitLuma(asset, track: track)
        print("CP6_10BIT_CODES source_low_bits=\(Set(sourceCodes.map { $0 & 3 }).count) output_low_bits=\(Set(outputCodes.map { $0 & 3 }).count) output_unique=\(Set(outputCodes).count)")
        XCTAssertGreaterThan(Set(outputCodes.map { $0 & 3 }).count, 1)
        let previewItem = try await MediaIO.videoItem(url: source, recipe: recipe)
        let previewGenerator = AVAssetImageGenerator(asset: original)
        previewGenerator.videoComposition = previewItem.videoComposition
        previewGenerator.appliesPreferredTrackTransform = true
        previewGenerator.maximumSize = CGSize(width: 256, height: 256)
        let previewFrame = try await previewGenerator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        let outputGenerator = AVAssetImageGenerator(asset: asset)
        outputGenerator.appliesPreferredTrackTransform = true
        outputGenerator.maximumSize = CGSize(width: 256, height: 256)
        let outputFrame = try await outputGenerator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        let decodedDifference = meanRGBDifference(previewFrame, outputFrame)
        print("CP6_HEVC_PREVIEW_EXPORT mean_rgb_difference=\(decodedDifference)")
        XCTAssertLessThan(decodedDifference, 0.05)
        XCTAssertEqual(metadata?["CVImageBufferColorPrimaries"] as? String, "ITU_R_709_2")
        XCTAssertEqual(metadata?["CVImageBufferTransferFunction"] as? String, "ITU_R_709_2")
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audioTracks.isEmpty)
    }

    func testBrushMaskExportMatchesReloadedPreview() throws {
        let source = fixtures.appendingPathComponent("test_media/photos/P7310233.JPG")
        let before = try checksum(source)
        var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        recipe.geometry.aspect = .fourFive
        var brush = EditMask(name: "Diver", kind: .brush)
        brush.strokes = [
            BrushStroke(operation: .add, points: [NormalizedPoint(0.45, 0.5), NormalizedPoint(0.55, 0.55)], size: 0.45, feather: 0.3),
            BrushStroke(operation: .erase, points: [NormalizedPoint(0.55, 0.55)], size: 0.08, feather: 0.4)
        ]
        brush.adjustment[.exposure] = 0.8
        brush.adjustment[.aquaHue] = 20
        recipe.masks = [brush]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProjectStore(directory: directory)
        try store.save(EditHistory(recipe))
        let restored = try store.load(id: recipe.id).current
        XCTAssertEqual(restored.masks, recipe.masks)
        let preview = try MediaIO.photoPreviewCGImage(url: source, recipe: restored)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: output) }
        try MediaIO.exportPhoto(url: source, to: output, recipe: restored)
        let sourceImage = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let exported = try XCTUnwrap(CGImageSourceCreateImageAtIndex(sourceImage, 0, nil))
        XCTAssertLessThan(meanRGBDifference(preview, exported), 0.12)
        XCTAssertEqual(try checksum(source), before)
    }

    func testVideoFitAndFillMatchPreviewAtExactSize() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        var frames: [CGImage] = []
        for mode in [FrameMode.fit, .fill] {
            var recipe = EditRecipe(sourcePath: source.path, kind: .video)
            recipe.geometry.aspect = .fourFive
            recipe.outputFrame = OutputFrame(width: 1080, height: 1920, mode: mode)
            recipe.color.setEffective(.exposure, to: 0.3)
            let input = AVURLAsset(url: source)
            let item = try await MediaIO.videoItem(url: source, recipe: recipe)
            let previewGenerator = AVAssetImageGenerator(asset: input)
            previewGenerator.videoComposition = item.videoComposition
            previewGenerator.appliesPreferredTrackTransform = true
            previewGenerator.maximumSize = CGSize(width: 128, height: 128)
            let preview = try await previewGenerator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            defer { try? FileManager.default.removeItem(at: output) }
            try await MediaIO.exportVideo(url: source, to: output, recipe: recipe)
            let exported = AVURLAsset(url: output)
            let tracks = try await exported.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let display = CGRect(origin: .zero, size: size).applying(transform).standardized
            XCTAssertEqual(Int(display.width), 1080)
            XCTAssertEqual(Int(display.height), 1920)
            let outputGenerator = AVAssetImageGenerator(asset: exported)
            outputGenerator.appliesPreferredTrackTransform = true
            outputGenerator.maximumSize = CGSize(width: 128, height: 128)
            let frame = try await outputGenerator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
            XCTAssertLessThan(meanRGBDifference(preview, frame), 0.15)
            frames.append(frame)
        }
        XCTAssertGreaterThan(meanRGBDifference(frames[0], frames[1]), 0.01)
    }

    @MainActor func testV6PlaybackPreviewCapKeepsFullExportAndLegacySize() async throws {
        let source = fixtures.appendingPathComponent("test_media/videos/GX011247.MP4")
        let asset = AVURLAsset(url: source)
        var recipe = EditRecipe(sourcePath: source.path, kind: .video)
        recipe.color.setEasy { $0.colorRecovery = 35 }
        recipe.geometry.aspect = .fourFive
        recipe.geometry.rotateQuarterTurns = 1
        var mask = EditMask(name: "Water", kind: .linear)
        mask.adjustment[.exposure] = 0.2
        recipe.masks = [mask]
        let preview = try await MediaIO.videoItem(url: source, recipe: recipe)
        let full = try await MediaIO.videoComposition(asset: asset, recipe: recipe)
        let previewSize = try XCTUnwrap(preview.videoComposition?.renderSize)
        XCTAssertLessThanOrEqual(max(previewSize.width, previewSize.height), 1920)
        XCTAssertGreaterThan(max(full.renderSize.width, full.renderSize.height), 3000)
        XCTAssertEqual(previewSize.width / previewSize.height,
                       full.renderSize.width / full.renderSize.height, accuracy: 0.002)

        func frame(_ composition: AVVideoComposition) async throws -> CGImage {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.videoComposition = composition
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 256, height: 256)
            return try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        }
        let previewFrame = try await frame(try XCTUnwrap(preview.videoComposition))
        let fullFrame = try await frame(full)
        XCTAssertLessThan(meanRGBDifference(previewFrame, fullFrame), 0.06)

        recipe.schemaVersion = 5
        recipe.rendererVersion = 5
        let legacy = try await MediaIO.videoItem(url: source, recipe: recipe)
        XCTAssertEqual(legacy.videoComposition?.renderSize, full.renderSize)
    }

    @MainActor func testProjectSaveNewOpenMissingAndTrash() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder.appendingPathComponent("legacy"))
        let source = fixtures.appendingPathComponent("test_media/photos/P7310233.JPG")
        let original = try checksum(source)
        let project = folder.appendingPathComponent("Dive.defractproject")
        let model = EditorModel(store: store)
        model.importURLs([source])
        model.change { $0.color.setEffective(.exposure, to: 0.4); $0.geometry.aspect = .fourFive }
        model.addMask(.brush)
        for _ in 0..<50 where model.items.first?.current.noiseAnalysis == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        let saved = try XCTUnwrap(model.draft)
        let missing = EditRecipe(sourcePath: folder.appendingPathComponent("offline.JPG").path, kind: .photo)
        model.items.append(EditHistory(missing))
        try model.saveProject(to: project)
        XCTAssertFalse(model.projectDirty)
        model.newProject()
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNil(model.selectedID)
        XCTAssertFalse(model.canUndo)
        model.openProject(project)
        XCTAssertEqual(model.items.count, 2)
        XCTAssertEqual(model.visibleItems.count, 1)
        XCTAssertEqual(model.missingSources, ["offline.JPG"])
        XCTAssertEqual(model.draft?.color.effective[.exposure], saved.color.effective[.exposure])
        XCTAssertEqual(model.draft?.masks, saved.masks)
        XCTAssertEqual(model.draft?.geometry, saved.geometry)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(try checksum(source), original)
        try model.moveCurrentProjectToTrash()
        XCTAssertNil(model.projectURL)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.path))
        XCTAssertEqual(try checksum(source), original)
    }

    @MainActor func testMissingProjectDeletionKeepsEditorState() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = folder.appendingPathComponent("Moved.defractproject")
        let model = EditorModel(store: ProjectStore(directory: folder.appendingPathComponent("legacy")))
        model.importURLs([fixtures.appendingPathComponent("test_media/photos/P7310233.JPG")])
        try model.saveProject(to: project)
        try FileManager.default.moveItem(at: project, to: folder.appendingPathComponent("Elsewhere.defractproject"))
        XCTAssertThrowsError(try model.moveCurrentProjectToTrash())
        XCTAssertEqual(model.projectURL, project)
        XCTAssertEqual(model.items.count, 1)
    }

    @MainActor func testLegacySessionMigratesOnlyAfterSave() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(directory: folder.appendingPathComponent("legacy"))
        let source = fixtures.appendingPathComponent("test_media/photos/P7310233.JPG")
        var recipe = EditRecipe(sourcePath: source.path, kind: .photo)
        recipe.lastModified = Date(timeIntervalSince1970: 1_700_000_000)
        try store.save(EditHistory(recipe))
        let model = EditorModel(store: store)
        XCTAssertTrue(model.projectDirty)
        XCTAssertEqual(model.selectedID, recipe.id)
        XCTAssertEqual(try store.load(id: recipe.id).current, recipe)
        let project = folder.appendingPathComponent("Recovered.defractproject")
        try model.saveProject(to: project)
        XCTAssertThrowsError(try store.load(id: recipe.id))
        let reopened = EditorModel(store: store)
        XCTAssertTrue(reopened.items.isEmpty)
        reopened.openProject(project)
        XCTAssertEqual(reopened.draft?.id, recipe.id)
        XCTAssertEqual(reopened.draft?.sourcePath, recipe.sourcePath)
    }
}

private actor DeferredSourceAnalysis {
    private struct Pending {
        let identity: NoiseAnalysisIdentity
        var continuation: CheckedContinuation<NoiseAnalysis, Error>?
    }
    private var pending: [Pending] = []
    private(set) var finished = 0
    private(set) var cancelledCompletions = 0
    var count: Int { pending.count }

    func request(_ url: URL, _ recipe: EditRecipe, _ identity: NoiseAnalysisIdentity) async throws -> NoiseAnalysis {
        defer {
            finished += 1
            if Task.isCancelled { cancelledCompletions += 1 }
        }
        return try await withCheckedThrowingContinuation { continuation in
            pending.append(Pending(identity: identity, continuation: continuation))
        }
    }

    func complete(_ index: Int, identity: NoiseAnalysisIdentity? = nil, fail: Bool = false) {
        guard pending.indices.contains(index), let continuation = pending[index].continuation else { return }
        pending[index].continuation = nil
        if fail { continuation.resume(throwing: CocoaError(.fileReadUnknown)); return }
        let water = WaterAnalysis(red: 0.03, green: 0.14, blue: 0.4, confidence: 1, samples: 80, frameCount: 1)
        continuation.resume(returning: NoiseAnalysis(identity: identity ?? pending[index].identity,
            chromaSigma: Double(index + 1) / 1000, luminanceSigma: 0.01,
            confidence: 1, validTiles: 12, frameCount: 1, water: water))
    }

    func finishAll() {
        for index in pending.indices where pending[index].continuation != nil {
            pending[index].continuation?.resume(throwing: CancellationError())
            pending[index].continuation = nil
        }
    }
}

private actor SourceAnalysisCalls {
    private(set) var count = 0
    private(set) var mainThreadStarts = 0
    private(set) var timings: [(String, Double)] = []

    private func recordStart() {
        count += 1
        if Thread.isMainThread { mainThreadStarts += 1 }
    }

    func analyze(_ url: URL, _ recipe: EditRecipe, _ identity: NoiseAnalysisIdentity) async throws -> NoiseAnalysis {
        recordStart()
        let start = CFAbsoluteTimeGetCurrent()
        let result = try await SourceNoiseAnalysis.analyze(url: url, recipe: recipe, identity: identity)
        timings.append((url.lastPathComponent, (CFAbsoluteTimeGetCurrent() - start) * 1000))
        return result
    }
}

private struct PhotoPreviewDelivery {
    let time: Double
    let width: Int
    let height: Int
    let fingerprint: SHA256.Digest
    var longEdge: Int { max(width, height) }
    init(_ image: NSImage) {
        time = CFAbsoluteTimeGetCurrent()
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        width = cg.width; height = cg.height
        fingerprint = SHA256.hash(data: Self.pixels(cg, size: CGSize(width: 64, height: 64)))
    }
    static func pixels(_ image: CGImage, size: CGSize? = nil) -> Data {
        let w = Int(size?.width ?? CGFloat(image.width)), h = Int(size?.height ?? CGFloat(image.height))
        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes {
            let c = CGContext(data: $0.baseAddress!, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return bytes
    }
}

private final class PhotoPreviewRenderProbe: @unchecked Sendable {
    struct Record { let source: UUID; let exposure: Double; let size: Int; let start: Double; var end: Double? }
    private let lock = NSLock()
    private let gate = DispatchSemaphore(value: 0)
    private var hold = false
    private var values: [Record] = []
    private var running = 0, peak = 0, held = 0
    var records: [Record] { lock.withLock { values } }
    var active: Int { lock.withLock { running } }
    var maximumActive: Int { lock.withLock { peak } }
    var heldCount: Int { lock.withLock { held } }
    func holdNext() { lock.withLock { hold = true } }
    func release() { gate.signal() }
    func render(_ url: URL, _ recipe: EditRecipe, _ mask: UUID?, _ size: Int) throws -> CGImage {
        let (index, shouldHold) = lock.withLock { () -> (Int, Bool) in
            let index = values.count
            values.append(Record(source: recipe.id, exposure: recipe.color.effective[.exposure], size: size, start: CFAbsoluteTimeGetCurrent()))
            running += 1; peak = max(peak, running)
            let pause = hold; hold = false; if pause { held += 1 }
            return (index, pause)
        }
        defer { lock.withLock { values[index].end = CFAbsoluteTimeGetCurrent(); running -= 1 } }
        if shouldHold { _ = gate.wait(timeout: .now() + 5) }
        return try MediaIO.photoPreviewCGImage(url: url, recipe: recipe, selectedMaskID: mask, maxPixelSize: size)
    }
}
extension MediaIntegrationTests {
    @MainActor func testVideoPreviewCoalescesStartupAndUsesFinalRecipe() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let calls=ControlledVideoBuilds();defer{calls.release()}
        let recipe=try await previewRecipe("videos/GX011247.MP4")
        let model=EditorModel(store:ProjectStore(directory:folder),makeVideoItem:calls.item,makeVideoComposition:calls.composition)
        var published=0
        let observation=model.$player.compactMap{$0}.sink{_ in published += 1};defer{observation.cancel()}
        calls.holdNext=true;model.items=[EditHistory(recipe)];model.select(recipe.id)
        try await workflowWait{calls.heldCount==1}
        model.beginGesture()
        for i in 0..<40 {model.change{$0.color.setEffective(.exposure,to:Double(i)*0.01)}}
        model.endGesture()
        XCTAssertEqual(calls.recipes.count,1);XCTAssertEqual(calls.active,1)
        calls.release()
        try await workflowWait{model.player != nil && calls.active==0}
        XCTAssertEqual(calls.recipes.count,2);XCTAssertEqual(calls.maximumActive,1)
        XCTAssertEqual(published,1)
        XCTAssertEqual(calls.recipes.last?.color.effective,model.draft?.color.effective)
        try await assertVideoPreviewPixels(model)
        XCTAssertNil(model.error)
    }

    @MainActor func testVideoPreviewReusesStateAndRejectsHeldTrimAndUndo() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let calls=ControlledVideoBuilds();defer{calls.release()}
        var recipe=try await previewRecipe("videos/GX011247.MP4")
        var mask=EditMask(name:"Local",kind:.radial);mask.adjustment[.exposure]=0.25;recipe.masks=[mask]
        let model=EditorModel(store:ProjectStore(directory:folder),makeVideoItem:calls.item,makeVideoComposition:calls.composition)
        model.items=[EditHistory(recipe)];model.select(recipe.id)
        try await workflowWait{model.player != nil && calls.active==0}
        let player=try XCTUnwrap(model.player),item=try XCTUnwrap(player.currentItem)
        defer{player.pause()}
        let initial=calls.recipes.count
        model.refresh();model.beginGesture();model.change{_ in};model.endGesture();model.refresh()
        try await Task.sleep(for:.milliseconds(60));XCTAssertEqual(calls.recipes.count,initial)
        calls.holdNext=true;model.beginGesture();model.change{$0.color.setEffective(.exposure,to:0.3)}
        try await workflowWait{calls.heldCount==1}
        for i in 0..<30 {model.change{$0.color.setEffective(.exposure,to:Double(i)*0.02)}}
        model.endGesture()
        model.change{$0.videoTrim.startSeconds=1;$0.videoTrim.endSeconds=1.7}
        calls.release()
        try await workflowWait{item.forwardPlaybackEndTime.isValid && abs(item.forwardPlaybackEndTime.seconds-1.7)<0.001 && player.currentTime().seconds>=0.99}
        XCTAssertTrue(model.player===player);XCTAssertTrue(player.currentItem===item)
        XCTAssertEqual(calls.recipes.last?.videoTrim,model.draft?.videoTrim)
        calls.holdNext=true;model.beginGesture();model.updateMask{$0.adjustment[.exposure]=0.7}
        try await workflowWait{calls.heldCount==2}
        model.showingOriginal=true;model.refresh();model.undo();calls.release()
        try await workflowWait{calls.recipes.last?.masks.isEmpty==true && calls.active==0}
        var original=try XCTUnwrap(model.draft);original.color=ColorState();original.masks=[];original.detail=TechnicalDetail()
        try await assertVideoPreviewPixels(model,expected:original)
        model.showingOriginal=false;model.redo()
        try await workflowWait{calls.recipes.last?.masks.first?.adjustment[.exposure]==0.7 && calls.active==0}
        try await assertVideoPreviewPixels(model)
        XCTAssertEqual(calls.maximumActive,1);XCTAssertNil(model.error)
    }

    @MainActor func testVideoPreviewWorkIsolatedAcrossSourcesAndReopen() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let calls=ControlledVideoBuilds();defer{calls.release()}
        let a=try await previewRecipe("videos/GX011123.MP4"),b=try await previewRecipe("videos/GX011247.MP4")
        let model=EditorModel(store:ProjectStore(directory:folder),makeVideoItem:calls.item,makeVideoComposition:calls.composition)
        calls.holdNext=true;model.items=[a,b].map(EditHistory.init);model.select(a.id)
        try await workflowWait{calls.heldCount==1}
        model.select(b.id);calls.failHeld=true;calls.release()
        try await workflowWait{model.player?.currentItem != nil && calls.active==0}
        XCTAssertEqual((model.player?.currentItem?.asset as? AVURLAsset)?.url.path,b.sourcePath)
        XCTAssertNil(model.error)
        calls.holdNext=true;model.beginGesture();model.change{$0.color.setEffective(.exposure,to:0.5)}
        try await workflowWait{calls.heldCount==2}
        let project=folder.appendingPathComponent("Pending.defractproject")
        try model.saveProject(to:project);model.newProject();XCTAssertNil(model.player)
        model.openProject(project);calls.release()
        try await workflowWait{model.player?.currentItem != nil && calls.active==0}
        XCTAssertEqual(model.draft?.id,b.id);XCTAssertEqual(model.draft?.color.effective[.exposure],0.5)
        XCTAssertEqual(calls.maximumActive,1);XCTAssertNil(model.error)
        try await assertVideoPreviewPixels(model)
    }

    @MainActor func testVideoColorEditsUpdatePausedFramesAndPreservePlaybackClock() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let recipe=try await previewRecipe("videos/GX011247.MP4"),model=EditorModel(store:ProjectStore(directory:folder))
        model.items=[EditHistory(recipe)];model.select(recipe.id)
        try await workflowWait{model.player?.currentItem?.status == .readyToPlay}
        let player=try XCTUnwrap(model.player),item=try XCTUnwrap(player.currentItem)
        defer{player.pause()}
        let output=AVPlayerItemVideoOutput(pixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]);item.add(output)
        await player.seek(to:CMTime(seconds:0.4,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
        func fingerprint()->UInt64? {
            let time=player.currentTime()
            guard output.hasNewPixelBuffer(forItemTime:time),let b=output.copyPixelBuffer(forItemTime:time,itemTimeForDisplay:nil) else{return nil}
            CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
            guard let address=CVPixelBufferGetBaseAddress(b) else {return nil}
            let bytes=address.assumingMemoryBound(to:UInt8.self),row=CVPixelBufferGetBytesPerRow(b),w=CVPixelBufferGetWidth(b),h=CVPixelBufferGetHeight(b)
            var hash:UInt64=1469598103934665603
            for y in stride(from:0,to:h,by:max(1,h/12)){for x in stride(from:0,to:w,by:max(1,w/12)){hash=(hash ^ UInt64(bytes[y*row+x*4+1])) &* 1099511628211}}
            return hash
        }
        var before:UInt64?
        try await workflowWait{before=fingerprint();return before != nil}
        model.change{$0.color.setEffective(.exposure,to:0.5)}
        try await workflowWait{guard let after=fingerprint() else{return false};return after != before}
        player.play();try await workflowWait{player.currentTime().seconds>0.43}
        let start=player.currentTime().seconds
        model.beginGesture()
        for i in 0..<12 {model.change{$0.color.setEffective(.exposure,to:0.5+Double(i)*0.01)};try await Task.sleep(for:.milliseconds(35))}
        model.endGesture();try await Task.sleep(for:.milliseconds(80))
        XCTAssertGreaterThan(player.currentTime().seconds,start+0.15)
        XCTAssertEqual(player.rate,1);XCTAssertTrue(model.player===player);XCTAssertTrue(player.currentItem===item)
        XCTAssertFalse(item.forwardPlaybackEndTime.isValid)
        player.pause();try await assertVideoPreviewPixels(model);XCTAssertNil(model.error)
    }

    @MainActor private func assertVideoPreviewPixels(_ model:EditorModel,expected:EditRecipe?=nil) async throws {
        let item=try XCTUnwrap(model.player?.currentItem),recipe=try XCTUnwrap(expected ?? model.draft)
        let actual=AVAssetImageGenerator(asset:item.asset),reference=AVAssetImageGenerator(asset:item.asset)
        actual.videoComposition=item.videoComposition
        reference.videoComposition=try await MediaIO.videoComposition(asset:AVURLAsset(url:URL(fileURLWithPath:recipe.sourcePath)),recipe:recipe,previewMaxPixelSize:1920)
        for g in [actual,reference]{g.appliesPreferredTrackTransform=true;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero}
        let time=CMTime(seconds:1.2,preferredTimescale:600),a=try await actual.image(at:time),b=try await reference.image(at:time)
        XCTAssertEqual(a.actualTime,b.actualTime)
        XCTAssertLessThan(meanRGBDifference(a.image,b.image),0.000001)
    }
}

@MainActor private final class ControlledVideoBuilds {
    var recipes:[EditRecipe]=[]
    var holdNext=false,failHeld=false
    private var continuation:CheckedContinuation<Void,Never>?
    private(set) var heldCount=0,active=0,maximumActive=0
    func release(){let saved=continuation;continuation=nil;saved?.resume()}
    private func begin(_ recipe:EditRecipe) async throws {
        recipes.append(recipe);active += 1;maximumActive=max(maximumActive,active)
        if holdNext {
            holdNext=false;heldCount += 1
            await withCheckedContinuation{continuation=$0}
            if failHeld {failHeld=false;active -= 1;throw CocoaError(.fileReadUnknown)}
        }
    }
    func item(_ url:URL,_ recipe:EditRecipe,_ overlay:UUID?) async throws->AVPlayerItem {
        try await begin(recipe);defer{active -= 1}
        return try await MediaIO.videoItem(url:url,recipe:recipe,selectedMaskID:overlay)
    }
    func composition(_ asset:AVURLAsset,_ recipe:EditRecipe,_ overlay:UUID?) async throws->AVVideoComposition {
        try await begin(recipe);defer{active -= 1}
        return try await MediaIO.videoComposition(asset:asset,recipe:recipe,selectedMaskID:overlay,previewMaxPixelSize:1920)
    }
}

private actor DeferredSubject {
    private var continuations: [CheckedContinuation<Data,Error>] = []
    var count: Int { continuations.count }
    func run(_ url: URL) async throws -> Data {
        try await withCheckedThrowingContinuation { continuations.append($0) }
    }
    func complete(_ index: Int, data: Data) { continuations[index].resume(returning:data) }
}
