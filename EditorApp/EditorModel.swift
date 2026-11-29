import SwiftUI
import AppKit
import AVKit
import EditorCore

private struct ProjectFile: Codable {
    var version = 1
    var items: [EditHistory]
    var selectedID: UUID?
}

@MainActor
final class EditorModel: ObservableObject {
    @Published var items: [EditHistory] = []
    @Published var draft: EditRecipe?
    @Published var image: NSImage?
    @Published var player: AVPlayer?
    @Published var error: String?
    @Published var autosaveFailed = false
    @Published var busy = false
    @Published var duration = 0.0
    @Published var seconds = 0.0
    @Published var showingOriginal = false
    @Published var selectedMaskID: UUID?
    @Published var overlayVisible = false
    @Published var maskPanelActive = false
    enum MaskTool: String { case edit, hand }
    @Published var temporaryHand = false
    @Published var maskTool: MaskTool = .hand { willSet { if newValue != maskTool { finishCanvasGesture() } } }
    private var activeStroke: (workspace: Int, source: UUID, path: String, mask: UUID, index: Int, geometry: Geometry, frame: OutputFrame?)?
    var strokeIsActive: Bool { activeStroke != nil }
    @Published var brushOperation: BrushOperation = .add { willSet { if newValue != brushOperation { endStroke() } } }
    @Published var brushSize = 0.08 { willSet { if newValue != brushSize { endStroke() } } }
    @Published var brushFeather = 0.5 { willSet { if newValue != brushFeather { endStroke() } } }
    @Published var detectingSubject = false
    @Published var sourceSize = CGSize.zero
    @Published var cropEditing = false
    @Published var exportSheetRequested = false
    @Published var exportProgress = 0.0
    @Published var lastExportURL: URL?
    @Published var exportPreviewFrame: OutputFrame?
    @Published var projectURL: URL?
    @Published var projectDirty = false
    @Published var missingSources: [String] = []
    var closeAfterExport = false
    var closeWindowAfterExport: (() -> Void)?

    private let store: ProjectStore
    private let analyzeSource: @Sendable (URL, EditRecipe, NoiseAnalysisIdentity) async throws -> NoiseAnalysis
    private let renderPhoto: @Sendable (URL, EditRecipe, UUID?, Int) throws -> CGImage
    private let makeVideoItem: @MainActor (URL, EditRecipe, UUID?) async throws -> AVPlayerItem
    private let makeVideoComposition: @MainActor (AVURLAsset, EditRecipe, UUID?) async throws -> AVVideoComposition
    private(set) var deliveredPhotoRevision = 0
    var previewRevision: Int { renderingRevision }
    private var renderingRevision = 0
    private var gestureStart: EditRecipe?
    private var previewTask: Task<Void, Never>?
    private var photoPreviewTimer: Task<Void, Never>?
    private var pendingPhotoPreview: PreviewRequest?
    private var latestPhotoPreview: PreviewRequest?
    private var photoPreviewGeneration = 0
    private var previewGesture = 0
    private var lastPhotoPreviewStart: ContinuousClock.Instant?
    private var videoPreviewTask: Task<Void, Never>?
    private var videoPreviewTimer: Task<Void, Never>?
    private var pendingVideoPreview: VideoPreviewRequest?
    private var latestVideoPreview: VideoPreviewRequest?
    private var installedVideoPreview: PreviewRequest?
    private var videoPreviewGeneration = 0
    private var lastVideoPreviewStart: ContinuousClock.Instant?
    private let segmentSubject: @Sendable (URL) async throws -> Data
    private var subjectGeneration = 0
    private var subjectTask: Task<Data, Error>?
    private var exportTask: Task<Void, Never>?
    private var photoExportTask: Task<Void, Error>?
    private var analysisTask: Task<NoiseAnalysis, Error>?
    private var analysisRevision = 0
    private var analysisRequestIdentity: NoiseAnalysisIdentity?
    private var previewSourcePath: String?
    private var legacyRecovery = false
    @Published private(set) var workspaceRevision = 0
    private var colorProbeTasks: [Task<Void, Never>] = []

    init(store: ProjectStore? = nil,
         segmentSubject: @escaping @Sendable (URL) async throws -> Data = { try VisionMask.foregroundPNG(url: $0) },
         analyzeSource: @escaping @Sendable (URL, EditRecipe, NoiseAnalysisIdentity) async throws -> NoiseAnalysis = {
             try await SourceNoiseAnalysis.analyze(url: $0, recipe: $1, identity: $2)
         },
         renderPhoto: @escaping @Sendable (URL, EditRecipe, UUID?, Int) throws -> CGImage = {
             try MediaIO.photoPreviewCGImage(url: $0, recipe: $1, selectedMaskID: $2, maxPixelSize: $3)
         },
         makeVideoItem: @escaping @MainActor (URL, EditRecipe, UUID?) async throws -> AVPlayerItem = {
             try await MediaIO.videoItem(url: $0, recipe: $1, selectedMaskID: $2)
         },
         makeVideoComposition: @escaping @MainActor (AVURLAsset, EditRecipe, UUID?) async throws -> AVVideoComposition = {
             try await MediaIO.videoComposition(asset: $0, recipe: $1, selectedMaskID: $2, previewMaxPixelSize: 1920)
         }) {
        self.segmentSubject = segmentSubject
        self.analyzeSource = analyzeSource
        self.renderPhoto = renderPhoto
        self.makeVideoItem = makeVideoItem
        self.makeVideoComposition = makeVideoComposition
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.store = store ?? ProjectStore(directory: support.appendingPathComponent("PhotoVideoEditor/Projects"))
        do {
            let loaded = try self.store.loadRecovering()
            items = loaded.histories.sorted { $0.current.lastModified > $1.current.lastModified }
            legacyRecovery = !items.isEmpty
            if !loaded.failedFiles.isEmpty {
                error = "Some saved sessions could not be opened. Their files were kept for recovery: \(loaded.failedFiles.map(\.lastPathComponent).joined(separator: ", "))"
            }
            let remembered = UserDefaults.standard.string(forKey: "selectedMediaID")
            let available = visibleItems
            let selected = available.first { $0.current.id.uuidString == remembered } ?? available.first
            if let selected { select(selected.current.id) }
            checkMissingSources()
            projectDirty = legacyRecovery
        } catch { self.error = "Saved edits could not be loaded: \(error.localizedDescription)" }
    }

    var selectedID: UUID? { draft?.id }
    var visibleItems: [EditHistory] { items.filter { FileManager.default.fileExists(atPath: $0.current.sourcePath) } }
    var projectName: String { projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled Project" }

    private func checkMissingSources() {
        missingSources = items.filter { !FileManager.default.fileExists(atPath: $0.current.sourcePath) }
            .map { URL(fileURLWithPath: $0.current.sourcePath).lastPathComponent }
    }

    private func clearWorkspace() {
        workspaceRevision += 1
        renderingRevision += 1
        cancelAnalysis()
        cancelPhotoPreview(); cancelVideoPreview(); cancelSubject()
        colorProbeTasks.forEach { $0.cancel() }; colorProbeTasks.removeAll()
        player?.pause(); player = nil; image = nil; draft = nil; items = []
        temporaryHand = false
        showingOriginal = false
        selectedMaskID = nil; previewSourcePath = nil; sourceSize = .zero
        duration = 0; seconds = 0; gestureStart = nil; activeStroke = nil; cropEditing = false
        exportPreviewFrame = nil; exportSheetRequested = false; lastExportURL = nil
        projectURL = nil; projectDirty = false; legacyRecovery = false
        missingSources = []; error = nil; autosaveFailed = false
        UserDefaults.standard.removeObject(forKey: "selectedMediaID")
    }

    private func retireLegacy() throws {
        guard legacyRecovery else { return }
        for history in items {
            let file = store.directory.appendingPathComponent(history.current.id.uuidString + ".json")
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
        legacyRecovery = false
    }

    @discardableResult func saveProject(to destination: URL) throws -> Bool {
        if finishGesture() { refresh() }
        scheduleNoiseAnalysisIfNeeded()
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let file = ProjectFile(items: items.map { EditHistory($0.current) }, selectedID: selectedID)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        try encoder.encode(file).write(to: destination, options: .atomic)
        try retireLegacy()
        projectURL = destination; projectDirty = false
        return true
    }

    func saveProject(as copy: Bool = false) -> Bool {
        if let projectURL, !copy {
            do { try saveProject(to: projectURL); return true }
            catch { self.error = "Could not save project: \(error.localizedDescription)"; return false }
        }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.init(filenameExtension: "defractproject")!]
        panel.nameFieldStringValue = projectURL?.lastPathComponent ?? "Untitled.defractproject"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do { try saveProject(to: url); return true }
        catch { self.error = "Could not save project: \(error.localizedDescription)"; return false }
    }

    func confirmTransition() -> Bool {
        if finishGesture() { refresh() }
        guard projectDirty || autosaveFailed else { return true }
        let alert = NSAlert(); alert.messageText = "Save changes to \(projectName)?"
        alert.informativeText = "Your project edits and imported file references will be lost if discarded. Original media will remain untouched."
        alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Discard"); alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return saveProject()
        case .alertSecondButtonReturn:
            do { try retireLegacy(); return true }
            catch { self.error = "Could not discard recovered session: \(error.localizedDescription)"; return false }
        default: return false
        }
    }

    func newProject() {
        guard !busy, confirmTransition() else { return }
        clearWorkspace()
    }

    func openProject() {
        guard !busy else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.init(filenameExtension: "defractproject")!]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProject(url)
    }

    func openProject(_ url: URL) {
        guard !busy else { return }
        do {
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
            let file = try decoder.decode(ProjectFile.self, from: Data(contentsOf: url))
            guard file.version == 1, file.items.allSatisfy({ $0.current.hasSupportedVersions }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard confirmTransition() else { return }
            clearWorkspace()
            items = file.items.map { EditHistory($0.current) }
            projectURL = url
            checkMissingSources()
            if let selected = visibleItems.first(where: { $0.current.id == file.selectedID }) ?? visibleItems.first { select(selected.current.id) }
            projectDirty = false
        } catch { self.error = "Could not open project: \(error.localizedDescription)" }
    }

    func deleteProject() {
        guard projectURL != nil, !busy else { return }
        let alert = NSAlert(); alert.messageText = "Delete “\(projectName)”?"
        alert.informativeText = "The saved project and its edits will be moved to Trash. Original photos, videos, and exported files will not be deleted." + (projectDirty ? " Unsaved project changes will also be discarded." : "")
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Move Project to Trash")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do { try moveCurrentProjectToTrash() }
        catch { self.error = "Could not move project to Trash: \(error.localizedDescription)" }
    }

    func moveCurrentProjectToTrash() throws {
        guard let url = projectURL else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        clearWorkspace()
    }
    var kind: MediaKind? { draft?.kind }
    var canUndo: Bool { items.first { $0.current.id == selectedID }?.undoStack.isEmpty == false }
    var canRedo: Bool { items.first { $0.current.id == selectedID }?.redoStack.isEmpty == false }
    var hasUnexportedEdits: Bool { autosaveFailed || items.contains { $0.current.hasUnexportedEdits } }

    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.jpeg, .png, .heic, .mpeg4Movie, .quickTimeMovie]
        guard panel.runModal() == .OK else { return }
        importURLs(panel.urls)
    }

    func importURLs(_ urls: [URL]) {
        for url in urls {
            if let existing = items.first(where: { $0.current.sourcePath == url.path }) {
                select(existing.current.id)
            } else {
                let kind: MediaKind = ["mp4", "mov"].contains(url.pathExtension.lowercased()) ? .video : .photo
                var recipe = EditRecipe(sourcePath: url.path, kind: kind, mappingVersion: 3)
                recipe.sourceFileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                if kind == .photo {
                    do { recipe.sourceColor = try MediaIO.photoSourceColorDescriptor(url: url) }
                    catch { self.error = "Source color metadata could not be read: \(error.localizedDescription)"; continue }
                }
                let history = EditHistory(recipe)
                do {
                    if legacyRecovery { try store.save(history) }
                    items.append(history)
                    projectDirty = true
                    select(history.current.id)
                    if kind == .video {
                        scheduleVideoColorProbe(id: history.current.id, url: url, expectedSize: recipe.sourceFileSize)
                    }
                } catch { self.error = "Could not save the new edit session: \(error.localizedDescription)" }
            }
        }
    }

    private func scheduleVideoColorProbe(id: UUID, url: URL, expectedSize: Int64?) {
        let revision = workspaceRevision
        let work = Task {
            do {
                let descriptor = try await MediaIO.sourceColorDescriptor(url: url, kind: .video)
                guard revision == workspaceRevision else { return }
                guard let index = items.firstIndex(where: { $0.current.id == id }),
                      items[index].current.sourcePath == url.path,
                      items[index].current.sourceFileSize == expectedSize else { return }
                items[index].setSourceColor(descriptor)
                if draft?.id == id {
                    let interpretationChanged = draft?.sourceColor?.analysisInterpretation != descriptor.analysisInterpretation
                    draft?.sourceColor = descriptor
                    if interpretationChanged {
                        draft?.noiseAnalysis = nil
                        draft?.renderWithAnalysis = false
                    }
                }
                persist(index)
                if selectedID == id { scheduleNoiseAnalysisIfNeeded() }
                if descriptor.dynamicRange == .hlg || descriptor.dynamicRange == .pq {
                    error = "This HDR source needs a verified SDR conversion before editing or export."
                }
            } catch {
                if revision == workspaceRevision { self.error = "Source color metadata could not be read: \(error.localizedDescription)" }
            }
        }
        colorProbeTasks.append(work)
    }

    func select(_ id: UUID) {
        guard let candidate = items.first(where: { $0.current.id == id }) else { return }
        guard FileManager.default.fileExists(atPath: candidate.current.sourcePath) else { return }
        finishGesture()
        guard let history = items.first(where: { $0.current.id == id }) else { return }
        let changedSource = selectedID != id
        let previousPlayer = changedSource ? player : nil
        if changedSource {
            showingOriginal = false
            cancelSubject()
            temporaryHand = false
            maskTool = .hand
            cancelAnalysis()
            cancelPhotoPreview()
            cancelVideoPreview()
        }
        draft = history.current
        selectedMaskID = history.current.masks.first?.id
        cropEditing = false
        if changedSource { lastExportURL = nil; exportProgress = 0; previewSourcePath = nil }
        UserDefaults.standard.set(id.uuidString, forKey: "selectedMediaID")
        if projectURL != nil && changedSource { projectDirty = true }
        scheduleNoiseAnalysisIfNeeded()
        refresh()
        previousPlayer?.pause()
        if changedSource { image = nil; player = nil }
    }

    func toggleCropEditing() {
        guard draft != nil else { return }
        finishGesture()
        if temporaryHand { temporaryHand = false }
        cropEditing.toggle()
        refresh()
    }

    func beginGesture() {
        if gestureStart == nil { gestureStart = draft; previewGesture += 1 }
    }
    func setEasy(_ update: (inout EasySettings) -> Void) {
        guard let current = draft, let snapshot = gestureStart ?? draft else { return }
        let sameSource = snapshot.id == current.id && snapshot.sourcePath == current.sourcePath
            && snapshot.videoTrim == current.videoTrim
            && snapshot.sourceColor?.analysisInterpretation == current.sourceColor?.analysisInterpretation
            && (snapshot.noiseAnalysis == nil || snapshot.noiseAnalysis?.identity == current.noiseAnalysis?.identity)
        let observations = sameSource ? SourceObservations(recipe: snapshot) : nil
        change { $0.color.setEasy(update, observations: observations) }
    }
    func endGesture() {
        finishGesture()
        scheduleNoiseAnalysisIfNeeded()
        refresh()
    }

    @discardableResult private func finishGesture() -> Bool {
        activeStroke = nil
        guard gestureStart != nil else { return false }
        commit()
        gestureStart = nil
        return true
    }

    func change(adoptingAnalysis: Bool = true, _ update: (inout EditRecipe) -> Void) {
        guard var recipe = draft else { return }
        let previous = recipe
        update(&recipe)
        let sourceChanged = recipe.sourcePath != previous.sourcePath || recipe.videoTrim != previous.videoTrim
            || recipe.sourceColor?.analysisInterpretation != previous.sourceColor?.analysisInterpretation
        if sourceChanged {
            cancelSubject()
            recipe.noiseAnalysis = nil
            recipe.renderWithAnalysis = false
            cancelAnalysis()
        } else if adoptingAnalysis && (recipe.color != previous.color || recipe.detail != previous.detail || recipe.masks != previous.masks) {
            recipe.renderWithAnalysis = (gestureStart ?? previous).noiseAnalysis?.identity.matches(recipe) == true
        }
        draft = recipe
        refresh()
        if gestureStart == nil {
            commit()
            if sourceChanged { scheduleNoiseAnalysisIfNeeded() }
        }
    }

    var selectedMask: EditMask? { draft?.masks.first { $0.id == selectedMaskID } }

    func selectMask(_ id: UUID) {
        finishCanvasGesture()
        selectedMaskID = id
        maskTool = selectedMask?.kind == .linear || selectedMask?.kind == .radial ? .edit : .hand
        refresh()
    }

    func addMask(_ kind: MaskKind) {
        guard kind != .subject, kind != .brush || self.kind == .photo else { return }
        let mask = EditMask(name: kind.rawValue.capitalized, kind: kind)
        change { $0.masks.append(mask) }
        selectMask(mask.id)
        maskTool = .edit
    }

    func updateMask(_ update: (inout EditMask) -> Void) {
        guard let selectedMaskID else { return }
        change { recipe in
            guard let index = recipe.masks.firstIndex(where: { $0.id == selectedMaskID }) else { return }
            update(&recipe.masks[index])
        }
    }

    func deleteSelectedMask() {
        finishCanvasGesture()
        guard let selectedMaskID else { return }
        change { $0.masks.removeAll { $0.id == selectedMaskID } }
        self.selectedMaskID = draft?.masks.first?.id
        refresh()
    }

    func duplicateSelectedMaskAsInverse() {
        finishCanvasGesture()
        guard let copy = selectedMask?.invertedCopy() else { return }
        change { recipe in
            guard let index = recipe.masks.firstIndex(where: { $0.id == selectedMaskID }) else { return }
            recipe.masks.insert(copy, at: index + 1)
        }
        selectMask(copy.id)
    }

    var easySubject: EditMask? {
        kind == .photo ? draft?.masks.first { $0.kind == .subject && $0.subjectEnhancement != nil } : nil
    }

    func setEnhanceSubject(_ value: Double) {
        guard value.isFinite, let id = easySubject?.id else { return }
        change(adoptingAnalysis: false) { recipe in
            guard let index = recipe.masks.firstIndex(where: { $0.id == id }) else { return }
            recipe.masks[index].subjectEnhancement = min(100, max(-100, value))
        }
    }

    func detectSubject(easy: Bool = false) {
        guard kind == .photo, let path = draft?.sourcePath, let id = selectedID else { return }
        if easy, let existing = easySubject { selectMask(existing.id); return }
        guard !detectingSubject else { return }
        finishGesture()
        subjectGeneration += 1
        let generation = subjectGeneration, workspace = workspaceRevision
        let segment = segmentSubject
        detectingSubject = true
        let work = Task.detached(priority: .userInitiated) { try await segment(URL(fileURLWithPath: path)) }
        subjectTask = work
        Task {
            defer {
                if subjectGeneration == generation { subjectTask = nil; detectingSubject = false }
            }
            do {
                let matte = try await work.value
                // Install after the current drag so async mask creation never splits
                // a slider/brush transaction or merges itself into that undo step.
                while gestureStart != nil && !work.isCancelled && subjectGeneration == generation
                    && workspaceRevision == workspace && selectedID == id && draft?.sourcePath == path {
                    try await Task.sleep(for: .milliseconds(30))
                }
                guard !work.isCancelled, subjectGeneration == generation, workspaceRevision == workspace,
                      selectedID == id, draft?.sourcePath == path else { return }
                var mask = EditMask(name: easy ? "Subject (Easy Beta)" : "Subject", kind: .subject)
                mask.mattePNG = matte
                if easy { mask.subjectEnhancement = 0 }
                change(adoptingAnalysis: !easy) { $0.masks.append(mask) }
                selectMask(mask.id)
            } catch {
                if !work.isCancelled, subjectGeneration == generation, workspaceRevision == workspace,
                   selectedID == id { self.error = error.localizedDescription }
            }
        }
    }

    func cancelSubject() {
        subjectGeneration += 1
        subjectTask?.cancel()
        subjectTask = nil
        detectingSubject = false
    }

    @discardableResult func beginStroke(at point: NormalizedPoint) -> Bool {
        endStroke()
        guard kind == .photo, let recipe = draft, let mask = selectedMask,
              mask.kind == .brush || mask.kind == .subject else { return false }
        beginGesture()
        activeStroke = (workspaceRevision, recipe.id, recipe.sourcePath, mask.id, mask.strokes.count, recipe.geometry, recipe.outputFrame)
        updateMask { $0.strokes.append(BrushStroke(operation: brushOperation, points: [point], size: brushSize, feather: brushFeather)) }
        return true
    }

    @discardableResult func extendStroke(to point: NormalizedPoint, disconnected: Bool = false, final: Bool = false) -> Bool {
        guard let active = activeStroke, active.workspace == workspaceRevision, let recipe = draft,
              active.source == recipe.id, active.path == recipe.sourcePath, active.mask == selectedMaskID,
              active.geometry == recipe.geometry, active.frame == recipe.outputFrame,
              let mask = selectedMask, mask.strokes.indices.contains(active.index) else { return false }
        let stroke = mask.strokes[active.index]
        if !disconnected, !final, let previous = stroke.points.last,
           hypot((previous.x - point.x) * sourceSize.width, (previous.y - point.y) * sourceSize.height) < 0.25 { return false }
        updateMask { mask in
            if disconnected {
                mask.strokes.append(BrushStroke(operation: stroke.operation, points: [point], size: stroke.size, feather: stroke.feather))
            } else if mask.strokes[active.index].points.last != point {
                mask.strokes[active.index].points.append(point)
            }
        }
        if disconnected { activeStroke?.index = (selectedMask?.strokes.count ?? 1) - 1 }
        return true
    }

    func finishCanvasGesture() { if gestureStart != nil { endGesture() } }

    func endStroke() {
        guard activeStroke != nil else { return }
        endGesture()
    }

    private func commit() {
        guard let draft, let index = items.firstIndex(where: { $0.current.id == draft.id }) else { return }
        items[index].apply { $0 = draft }
        self.draft = items[index].current
        projectDirty = true
        do { if legacyRecovery { try store.save(items[index]) }; autosaveFailed = false }
        catch { autosaveFailed = true; self.error = "Autosave failed; edits remain in memory. \(error.localizedDescription)" }
    }

    func undo() {
        finishGesture()
        guard let id = selectedID, let index = items.firstIndex(where: { $0.current.id == id }) else { return }
        items[index].undo()
        draft = items[index].current
        projectDirty = true
        persist(index)
        scheduleNoiseAnalysisIfNeeded()
        refresh()
    }

    func redo() {
        finishGesture()
        guard let id = selectedID, let index = items.firstIndex(where: { $0.current.id == id }) else { return }
        items[index].redo()
        draft = items[index].current
        projectDirty = true
        persist(index)
        scheduleNoiseAnalysisIfNeeded()
        refresh()
    }

    private func persist(_ index: Int) {
        if projectURL != nil { projectDirty = true }
        do { if legacyRecovery { try store.save(items[index]) }; autosaveFailed = false }
        catch { autosaveFailed = true; self.error = "Autosave failed; edits remain in memory. \(error.localizedDescription)" }
    }

    private func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        analysisRequestIdentity = nil
        analysisRevision += 1
    }

    private func scheduleNoiseAnalysisIfNeeded() {
        guard let recipe = draft, (recipe.rendererVersion ?? 1) >= 4 else { return }
        if recipe.kind == .video && recipe.sourceColor == nil { return }
        let url = URL(fileURLWithPath: recipe.sourcePath)
        guard let identity = try? SourceNoiseAnalysis.identity(recipe: recipe, url: url) else { return }
        if analysisRequestIdentity != identity { cancelAnalysis() }
        if recipe.noiseAnalysis?.identity == identity { return }
        if analysisRequestIdentity == identity { return }
        if gestureStart != nil,
           let committed = items.first(where: { $0.current.id == recipe.id })?.current,
           !identity.matches(committed) { return }
        let revision = analysisRevision
        analysisRequestIdentity = identity
        if recipe.noiseAnalysis != nil, let index = items.firstIndex(where: { $0.current.id == recipe.id }) {
            items[index].setNoiseAnalysis(nil)
            draft?.noiseAnalysis = nil
            persist(index)
        }
        let analyze = analyzeSource
        let work = Task.detached(priority: .utility) {
            try await analyze(url, recipe, identity)
        }
        analysisTask = work
        Task {
            defer {
                if analysisRevision == revision { analysisTask = nil; analysisRequestIdentity = nil }
            }
            do {
                let result = try await work.value
                guard result.identity == identity, analysisRevision == revision, selectedID == recipe.id,
                      let index = items.firstIndex(where: { $0.current.id == recipe.id }),
                      let activeDraft = draft,
                      let draftIdentity = try? SourceNoiseAnalysis.identity(recipe: activeDraft, url: url),
                      draftIdentity == identity,
                      let currentIdentity = try? SourceNoiseAnalysis.identity(recipe: items[index].current, url: url),
                      currentIdentity == identity else { return }
                items[index].setNoiseAnalysis(result)
                draft?.noiseAnalysis = result
                persist(index)
                refresh()
            } catch is CancellationError {
                return
            } catch {
                if analysisRevision == revision && selectedID == recipe.id {
                    self.error = "Source noise analysis is unavailable; manual Detail controls remain usable. \(error.localizedDescription)"
                }
            }
        }
    }

    func saveForClose() -> Bool {
        if gestureStart != nil { endGesture() }
        return confirmTransition()
    }

    private struct PreviewRequest {
        var recipe: EditRecipe
        var overlayID: UUID?
        var revision: Int
        var workspace: Int
        var gesture: Int
        var interactive: Bool
        var original: Bool
        var cropEditing: Bool
        var generation = 0

        // Only ordered snapshots of this same active gesture may make intermediate progress.
        // Source, presentation, geometry, mask topology and render-evidence changes invalidate it.
        func continues(_ previous: Self) -> Bool {
            interactive && previous.interactive && gesture == previous.gesture && sameContext(previous)
        }

        private func sameContext(_ previous: Self) -> Bool {
            workspace == previous.workspace && recipe.id == previous.recipe.id
                && recipe.sourcePath == previous.recipe.sourcePath && recipe.kind == previous.recipe.kind
                && recipe.videoTrim == previous.recipe.videoTrim && recipe.videoCodec == previous.recipe.videoCodec
                && recipe.sourceColor?.analysisInterpretation == previous.recipe.sourceColor?.analysisInterpretation
                && recipe.rendererVersion == previous.recipe.rendererVersion
                && recipe.sourceFileSize == previous.recipe.sourceFileSize
                && original == previous.original && cropEditing == previous.cropEditing
                && overlayID == previous.overlayID && recipe.geometry == previous.recipe.geometry
                && recipe.outputFrame == previous.recipe.outputFrame
                && RenderPlan(recipe: recipe).noiseAnalysis == RenderPlan(recipe: previous.recipe).noiseAnalysis
                && recipe.masks.count == previous.recipe.masks.count
                && zip(recipe.masks, previous.recipe.masks).allSatisfy {
                    $0.id == $1.id && $0.kind == $1.kind && $0.enabled == $1.enabled && $0.inverted == $1.inverted
                }
        }

        func sameVideoPixels(_ previous: Self) -> Bool {
            sameContext(previous) && recipe.color.effective == previous.recipe.color.effective
                && recipe.detail == previous.recipe.detail && recipe.masks == previous.recipe.masks
        }
    }

    private func cancelPhotoPreview() {
        photoPreviewGeneration += 1
        pendingPhotoPreview = nil
        latestPhotoPreview = nil
        photoPreviewTimer?.cancel()
        photoPreviewTimer = nil
        lastPhotoPreviewStart = nil
        // Cancellation can skip queued work, but a synchronous CI render must finish.
        // Retain its occupied slot until completion, even across selection/project changes.
        previewTask?.cancel()
    }

    private func enqueuePhotoPreview(_ request: PreviewRequest) {
        var request = request
        if latestPhotoPreview.map({ !request.continues($0) }) ?? true {
            cancelPhotoPreview()
        }
        request.generation = photoPreviewGeneration
        latestPhotoPreview = request
        pendingPhotoPreview = request
        startPhotoPreviewIfNeeded()
    }

    private func startPhotoPreviewIfNeeded() {
        guard previewTask == nil, photoPreviewTimer == nil, let next = pendingPhotoPreview else { return }
        // Leading edge is immediate. Subsequent starts are paced, not debounced: new input
        // replaces the pending snapshot without restarting this clock or cancelling a render.
        if next.interactive, let start = lastPhotoPreviewStart {
            let deadline = start.advanced(by: .milliseconds(33))
            if ContinuousClock.now < deadline {
                photoPreviewTimer = Task { [weak self] in
                    do { try await Task.sleep(until: deadline, clock: .continuous) }
                    catch { return }
                    guard !Task.isCancelled, let self else { return }
                    self.photoPreviewTimer = nil
                    self.startPhotoPreviewIfNeeded()
                }
                return
            }
        }
        pendingPhotoPreview = nil
        lastPhotoPreviewStart = .now
        let render = renderPhoto
        previewTask = Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result {
                try Task.checkCancellation()
                return try render(URL(fileURLWithPath: next.recipe.sourcePath), next.recipe,
                                  next.overlayID, next.interactive ? 900 : 1800)
            }
            await self?.finishPhotoPreview(next, result: result)
        }
    }

    private func finishPhotoPreview(_ request: PreviewRequest, result: Result<CGImage, Error>) {
        previewTask = nil
        if let latest = latestPhotoPreview, request.generation == latest.generation,
           request.generation == photoPreviewGeneration,
           (request.interactive ? gestureStart != nil && request.gesture == previewGesture : request.revision == renderingRevision) {
            switch result {
            case .success(let cg): deliveredPhotoRevision = request.revision; image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            case .failure(let failure):
                if !(failure is CancellationError), request.revision == renderingRevision { error = failure.localizedDescription }
            }
        }
        startPhotoPreviewIfNeeded()
    }

    private struct VideoPreviewRequest {
        var preview: PreviewRequest
        var wasPlaying: Bool
        var position: CMTime
    }

    private func cancelVideoPreview(clearInstalled: Bool = true) {
        videoPreviewGeneration += 1
        pendingVideoPreview = nil; latestVideoPreview = nil
        videoPreviewTimer?.cancel(); videoPreviewTimer = nil
        lastVideoPreviewStart = nil
        if clearInstalled { installedVideoPreview = nil }
        // AVFoundation construction/seek may ignore cancellation. Keep its slot occupied.
        videoPreviewTask?.cancel()
    }

    private func enqueueVideoPreview(_ request: VideoPreviewRequest) {
        var request = request
        if let previous = latestVideoPreview,
           !request.preview.continues(previous.preview), !request.preview.sameVideoPixels(previous.preview) {
            cancelVideoPreview(clearInstalled: false)
        }
        request.preview.generation = videoPreviewGeneration
        latestVideoPreview = request; pendingVideoPreview = request
        if !request.preview.interactive {
            videoPreviewTimer?.cancel(); videoPreviewTimer = nil
        }
        startVideoPreviewIfNeeded()
    }

    private func videoPreviewIsCurrent(_ request: PreviewRequest) -> Bool {
        guard request.generation == videoPreviewGeneration, request.workspace == workspaceRevision,
              let latest = latestVideoPreview?.preview else { return false }
        return request.sameVideoPixels(latest) || (request.interactive && gestureStart != nil && request.gesture == previewGesture)
    }

    private func startVideoPreviewIfNeeded() {
        guard videoPreviewTask == nil, videoPreviewTimer == nil, let next = pendingVideoPreview else { return }
        if let installed = installedVideoPreview, player?.currentItem != nil,
           next.preview.sameVideoPixels(installed) {
            pendingVideoPreview = nil
            installedVideoPreview = next.preview
            return
        }
        if next.preview.interactive, let start = lastVideoPreviewStart {
            let deadline = start.advanced(by: .milliseconds(16))
            if ContinuousClock.now < deadline {
                videoPreviewTimer = Task { [weak self] in
                    do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                    guard !Task.isCancelled, let self else { return }
                    self.videoPreviewTimer = nil; self.startVideoPreviewIfNeeded()
                }
                return
            }
        }
        pendingVideoPreview = nil; lastVideoPreviewStart = .now
        videoPreviewTask = Task { [weak self] in
            guard let self else { return }
            defer { self.videoPreviewTask = nil; self.startVideoPreviewIfNeeded() }
            do {
                try Task.checkCancellation()
                guard self.videoPreviewIsCurrent(next.preview) else { return }
                try await self.updateVideoPreview(next)
            } catch {
                if !(error is CancellationError), next.preview.revision == self.renderingRevision,
                   self.videoPreviewIsCurrent(next.preview) { self.error = error.localizedDescription }
            }
        }
    }

    private func updateVideoPreview(_ request: VideoPreviewRequest) async throws {
        let snapshot = request.preview, recipe = snapshot.recipe
        let url = URL(fileURLWithPath: recipe.sourcePath), asset = AVURLAsset(url: url)
        let activePlayer = player
        if previewSourcePath == url.path, let item = activePlayer?.currentItem {
            let composition = try await makeVideoComposition(asset, recipe, snapshot.overlayID)
            guard videoPreviewIsCurrent(snapshot), player === activePlayer, player?.currentItem === item else { return }
            item.videoComposition = composition
            installedVideoPreview = snapshot
            let end = recipe.videoTrim.endSeconds.map { CMTime(seconds: $0, preferredTimescale: 600) } ?? .invalid
            let previousEnd = item.forwardPlaybackEndTime
            // Reassigning an unchanged invalid end can reset AVPlayer's playback clock.
            if previousEnd.isValid != end.isValid || (end.isValid && CMTimeCompare(previousEnd, end) != 0) {
                item.forwardPlaybackEndTime = end
            }
            let current = item.currentTime().seconds
            if current < recipe.videoTrim.startSeconds || current >= (recipe.videoTrim.endSeconds ?? duration) {
                await activePlayer?.seek(to: CMTime(seconds: recipe.videoTrim.startSeconds, preferredTimescale: 600))
            }
            return
        }
        let item = try await makeVideoItem(url, recipe, snapshot.overlayID)
        guard videoPreviewIsCurrent(snapshot) else { return }
        let assetDuration = try await asset.load(.duration)
        let track = try await asset.loadTracks(withMediaType: .video).first
        let size = try await track?.load(.naturalSize) ?? .zero
        let transform = try await track?.load(.preferredTransform) ?? .identity
        guard videoPreviewIsCurrent(snapshot) else { return }
        let next = AVPlayer(playerItem: item)
        player = next; previewSourcePath = url.path; installedVideoPreview = snapshot
        duration = assetDuration.seconds.isFinite ? assetDuration.seconds : 0
        sourceSize = CGRect(origin: .zero, size: size).applying(transform).standardized.size
        let start = recipe.videoTrim.startSeconds, end = recipe.videoTrim.endSeconds ?? assetDuration.seconds
        let seek = request.position.seconds < start || request.position.seconds >= end
            ? CMTime(seconds: start, preferredTimescale: 600) : request.position
        await next.seek(to: seek)
        guard videoPreviewIsCurrent(snapshot), player === next else { return }
        if request.wasPlaying { next.play() }
    }

    func refresh() {
        guard let recipe = draft else { return }
        renderingRevision += 1
        let revision = renderingRevision
        let url = URL(fileURLWithPath: recipe.sourcePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            cancelPhotoPreview()
            cancelVideoPreview()
            image = nil
            player?.pause()
            player = nil
            error = "Source is missing: \(url.lastPathComponent). Relink it to continue."
            return
        }
        var renderRecipe = recipe
        if showingOriginal { renderRecipe.color = ColorState(); renderRecipe.masks = []; renderRecipe.detail = TechnicalDetail() }
        if cropEditing { renderRecipe.geometry = Geometry(); renderRecipe.outputFrame = nil }
        else if let exportPreviewFrame { renderRecipe.outputFrame = exportPreviewFrame }
        if recipe.kind == .photo {
            cancelVideoPreview()
            player = nil
            if previewSourcePath != url.path {
                sourceSize = (try? MediaIO.photoImage(url: url).extent.size) ?? .zero
                previewSourcePath = url.path
            }
            let overlayID = overlayVisible && maskPanelActive && !cropEditing && !showingOriginal ? selectedMaskID : nil
            enqueuePhotoPreview(PreviewRequest(recipe: renderRecipe, overlayID: overlayID,
                revision: revision, workspace: workspaceRevision, gesture: previewGesture,
                interactive: gestureStart != nil, original: showingOriginal, cropEditing: cropEditing))
        } else {
            cancelPhotoPreview()
            image = nil
            let overlayID = overlayVisible && maskPanelActive && !cropEditing && !showingOriginal ? selectedMaskID : nil
            let previous = latestVideoPreview
            let sameSource = previous?.preview.workspace == workspaceRevision
                && previous?.preview.recipe.id == recipe.id && previous?.preview.recipe.sourcePath == url.path
            let playing = player.map { $0.rate > 0 } ?? (sameSource ? previous?.wasPlaying ?? false : false)
            let position = player?.currentTime() ?? (sameSource ? previous?.position ?? .zero : .zero)
            enqueueVideoPreview(VideoPreviewRequest(preview: PreviewRequest(recipe: renderRecipe, overlayID: overlayID,
                revision: revision, workspace: workspaceRevision, gesture: previewGesture,
                interactive: gestureStart != nil, original: showingOriginal, cropEditing: cropEditing),
                wasPlaying: playing, position: position))
        }
    }

    func previewExport(_ frame: OutputFrame) {
        exportPreviewFrame = frame
        refresh()
    }

    func clearExportPreview() {
        exportPreviewFrame = nil
        refresh()
    }

    func startExport(_ options: ExportOptions, overwrite: Bool) throws {
        guard let current = draft, !busy else { return }
        let destination = try options.destination(kind: current.kind)
        let source = URL(fileURLWithPath: current.sourcePath)
        guard destination.standardizedFileURL != source.standardizedFileURL else {
            throw NSError(domain: "Editor", code: 9, userInfo: [NSLocalizedDescriptionKey: "The export destination is the original file."])
        }
        guard current.kind == .photo || (options.width % 2 == 0 && options.height % 2 == 0) else {
            throw NSError(domain: "Editor", code: 32, userInfo: [NSLocalizedDescriptionKey: "Video dimensions must be even pixel values."])
        }
        try FileManager.default.createDirectory(at: options.folder, withIntermediateDirectories: true)
        change { $0.outputFrame = options.outputFrame; $0.videoCodec = options.videoCodec }
        guard let snapshot = draft else { return }
        busy = true
        exportProgress = 0
        lastExportURL = nil
        exportTask = Task { [weak self] in
            guard let self else { return }
            do {
                if snapshot.kind == .video {
                    try await MediaIO.exportVideo(url: source, to: destination, recipe: snapshot, overwrite: overwrite) { [weak self] value in
                        Task { @MainActor in self?.exportProgress = value }
                    }
                } else {
                    self.exportProgress = 0.1
                    let quality = options.preset == .instagram ? 0.88 : options.preset == .general ? 0.90 : 0.95
                    let work = Task.detached(priority: .userInitiated) {
                        try MediaIO.exportPhoto(url: source, to: destination, recipe: snapshot,
                                                format: options.photoFormat, quality: quality, overwrite: overwrite)
                    }
                    self.photoExportTask = work
                    try await work.value
                }
                if Task.isCancelled { throw CancellationError() }
                if let index = self.items.firstIndex(where: { $0.current.id == snapshot.id }), self.items[index].current == snapshot {
                    self.items[index].markExported()
                    self.persist(index)
                    if self.selectedID == snapshot.id { self.draft = self.items[index].current }
                }
                self.exportProgress = 1
                self.lastExportURL = destination
                if self.closeAfterExport && !self.autosaveFailed {
                    self.closeAfterExport = false
                    self.closeWindowAfterExport?()
                }
            } catch is CancellationError {
                self.exportProgress = 0
            } catch {
                self.error = "Export failed: \(error.localizedDescription)"
            }
            self.busy = false
            self.photoExportTask = nil
            self.exportTask = nil
        }
    }

    func cancelExport() {
        photoExportTask?.cancel()
        exportTask?.cancel()
    }

    func relink() {
        guard let id = selectedID else { return }
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let expected = draft?.sourceFileSize,
           let actual = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init),
           actual != expected {
            error = "The selected file has a different size from the missing source. Choose the original file."
            return
        }
        let kind = draft?.kind
        let photoColor: SourceColorDescriptor?
        if kind == .photo {
            do { photoColor = try MediaIO.photoSourceColorDescriptor(url: url) }
            catch { self.error = "Source color metadata could not be read: \(error.localizedDescription)"; return }
        } else { photoColor = nil }
        change { $0.sourcePath = url.path; $0.sourceColor = photoColor }
        if kind == .video { scheduleVideoColorProbe(id: id, url: url, expectedSize: draft?.sourceFileSize) }
        select(id)
    }
}
