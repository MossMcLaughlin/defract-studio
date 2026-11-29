import SwiftUI
import AppKit
import AVKit
import CoreImage
import EditorCore

@main
struct EditorApp: App {
    @NSApplicationDelegateAdaptor(EditorApplicationDelegate.self) private var applicationDelegate
    @StateObject private var model = EditorModel()
    var body: some Scene {
        WindowGroup("Defract Studio") {
            EditorView(model: model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Project", action: model.newProject).keyboardShortcut("n")
                Button("Open Project…", action: model.openProject).keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Project", action: { _ = model.saveProject() }).keyboardShortcut("s")
                Button("Save Project As…", action: { _ = model.saveProject(as: true) }).keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Delete Project…", action: model.deleteProject).disabled(model.projectURL == nil)
            }
        }
    }
}


struct EditorView: View {
    @ObservedObject var model: EditorModel
    @AppStorage("sidebarVisible") private var sidebarVisible = true
    @AppStorage("inspectorMode") private var inspectorMode = "Advanced"
    @AppStorage("inspectorTab") private var inspectorTab = "Global"
    @AppStorage("shownManualHelp") private var shownManualHelp = false
    @State private var selectedBand = 0
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    @State private var confirmReset = false
    @State private var showingEasyHelp = false
    @State private var cropExpanded = false
    @State private var collapsedAdvanced: Set<String> = []
    @State private var toolbarLeadingWidth: CGFloat = 0
    @State private var toolbarTrailingWidth: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            HStack(spacing: 0) {
                if sidebarVisible { sidebar }
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                inspector.frame(width: 340)
            }
        }
        .preferredColorScheme(.dark)
        .background(EditorTheme.canvas)
        .alert("Editor notice", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
            if model.draft != nil { Button("Relink…") { model.error = nil; model.relink() } }
        } message: { Text(model.error ?? "") }
        .confirmationDialog("Reset all global adjustments?", isPresented: $confirmReset) {
            Button("Reset All", role: .destructive) { model.change {
                $0.color = ColorState(mappingVersion: $0.color.underwaterMappingVersion)
                if ($0.rendererVersion ?? 1) >= 4 { $0.detail = TechnicalDetail() }
            } }
        }
        .sheet(isPresented: Binding(get: { !model.missingSources.isEmpty }, set: { if !$0 { model.missingSources = [] } })) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Missing source files").font(.headline)
                Text("\(model.missingSources.count) previously linked files could not be found. They will be hidden from the media browser.")
                DisclosureGroup("View missing files") {
                    ForEach(model.missingSources, id: \.self) { Text($0).frame(maxWidth: .infinity, alignment: .leading) }
                }
                HStack { Spacer(); Button("OK") { model.missingSources = [] }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width: 390)
        }
        .onAppear { model.maskPanelActive = inspectorTab == "Masks"; model.refresh() }
        .onChange(of: model.workspaceRevision) { _, _ in
            resetZoom()
        }
        .sheet(isPresented: $model.exportSheetRequested) { ExportSheet(model: model) }
        .background(WindowCloseObserver(model: model).frame(width: 0, height: 0))
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                if !sidebarVisible {
                    Button("Show Files", systemImage: "sidebar.left") { sidebarVisible = true }
                        .labelStyle(.iconOnly).buttonStyle(EditorButtonStyle()).help("Show Files")
                }
                Button("Undo", systemImage: "arrow.uturn.backward", action: model.undo)
                    .buttonStyle(EditorButtonStyle()).disabled(!model.canUndo)
                    .keyboardShortcut("z", modifiers: .command).help("Undo")
                Button("Redo", systemImage: "arrow.uturn.forward", action: model.redo)
                    .buttonStyle(EditorButtonStyle()).disabled(!model.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo")
                EditorTheme.divider.frame(width: 1, height: 18).padding(.horizontal, 3)
                Button { model.showingOriginal.toggle(); model.refresh() } label: {
                    HStack(spacing: 6) {
                        Label("Compare", systemImage: "rectangle.split.2x1")
                        if model.showingOriginal { Text("Original").font(EditorTheme.helper) }
                    }
                }
                .buttonStyle(EditorButtonStyle(active: model.showingOriginal))
                .disabled(model.draft == nil).help("Toggle original and edited preview")
                .accessibilityLabel("Compare")
                .accessibilityValue(model.showingOriginal ? "Original" : "Edited")
            }
            .fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { toolbarLeadingWidth = $0 }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if model.busy { ProgressView().controlSize(.small) }
                Button("Export…", systemImage: "square.and.arrow.up") { model.exportSheetRequested = true }
                    .buttonStyle(EditorButtonStyle(primary: true))
                    .disabled(model.draft == nil || model.busy || model.sourceSize == .zero)
                    .keyboardShortcut("e", modifiers: .command).help("Export selected file")
            }
            .fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { toolbarTrailingWidth = $0 }
        }
        .overlay {
            if let recipe = model.draft {
                let name = URL(fileURLWithPath: recipe.sourcePath).lastPathComponent
                GeometryReader { geometry in
                    let side = max(toolbarLeadingWidth, toolbarTrailingWidth) + 12
                    Text(name).font(EditorTheme.control)
                        .foregroundStyle(EditorTheme.primaryText)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(width: max(0, geometry.size.width - 2 * side))
                        .help(name)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(EditorTheme.toolbar)
        .overlay(alignment: .bottom) { EditorTheme.divider.frame(height: 1) }
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Button("Import", systemImage: "square.and.arrow.down", action: model.importFiles)
                    .buttonStyle(EditorButtonStyle()).help("Import photos or videos")
                Button("Hide Files", systemImage: "sidebar.left") { sidebarVisible = false }
                    .labelStyle(.iconOnly).buttonStyle(EditorButtonStyle()).help("Hide Files")
            }
            .padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.visibleItems, id: \.current.id) { history in
                        let recipe = history.current
                        let name = URL(fileURLWithPath: recipe.sourcePath).lastPathComponent
                        let selected = model.selectedID == recipe.id
                        Button { model.select(recipe.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                MediaThumbnail(path: recipe.sourcePath, kind: recipe.kind)
                                Text(name).lineLimit(1).truncationMode(.middle).font(EditorTheme.helper)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                            .background(selected ? EditorTheme.pacific.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? EditorTheme.focusBlue.opacity(0.75) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(name)
                        .accessibilityLabel("Select \(name)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 6)
            }
        }
        .frame(width: 128)
        .foregroundStyle(EditorTheme.primaryText)
        .background(EditorTheme.panel)
        .overlay(alignment: .trailing) { EditorTheme.divider.frame(width: 1) }
    }

    private var preview: some View {
        let cropInset = model.cropEditing ? CropOverlay.canvasInset : 0
        return VStack(spacing: 4) {
            Spacer(minLength: 0)
            if let player = model.player {
                PlayerView(player: player).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(cropInset)
                    .overlay {
                        if model.cropEditing { CropOverlay(model: model) }
                        else if inspectorTab == "Masks", model.selectedMask?.kind == .linear || model.selectedMask?.kind == .radial {
                            GradientOverlay(model: model)
                        }
                    }
            } else if let image = model.image {
                GeometryReader { geometry in
                    ZStack {
                        Image(nsImage: image).resizable().scaledToFit()
                            .frame(width: max(1, geometry.size.width - 2 * cropInset),
                                   height: max(1, geometry.size.height - 2 * cropInset))
                            .scaleEffect(zoom)
                            .offset(pan)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                        if model.cropEditing { CropOverlay(model: model, zoom: zoom, pan: pan) }
                        else if inspectorTab == "Masks", model.selectedMask?.kind == .linear || model.selectedMask?.kind == .radial {
                            GradientOverlay(model: model, canvasZoom: zoom).scaleEffect(zoom).offset(pan)
                                .allowsHitTesting(model.maskTool == .edit && !model.temporaryHand)
                        }
                    }
                    .contentShape(Rectangle())
                    .overlay {
                        if let recipe = model.draft, !model.cropEditing {
                            PhotoCanvasInput(model: model,
                                projection: CanvasProjection(sourceSize: model.sourceSize, geometry: recipe.geometry,
                                    frame: recipe.outputFrame, viewSize: geometry.size, zoom: zoom, pan: pan),
                                masks: inspectorTab == "Masks",
                                onPan: { proposed in
                                    pan = constrainedPan(proposed, viewSize: geometry.size, imageSize: image.size)
                                }, onScroll: { delta, location in
                                    changeZoom(by: delta, at: location, viewSize: geometry.size)
                                })
                        }
                    }
                    .onChange(of: geometry.size) { _, size in
                        pan = constrainedPan(pan, viewSize: size, imageSize: image.size)
                    }
                    .onChange(of: image.size) { _, size in
                        pan = constrainedPan(pan, viewSize: geometry.size, imageSize: size)
                    }
                    .onChange(of: zoom) { _, _ in
                        pan = constrainedPan(pan, viewSize: geometry.size, imageSize: image.size)
                    }
                }
                .clipped()
            } else if model.draft == nil {
                Button("Open Photos or Videos", action: model.importFiles)
                    .font(.title2)
            } else { ProgressView() }
            Spacer(minLength: 0)
            if model.kind == .video {
                videoControls
                HStack { cropButton; Spacer(); mediaDimensions }
            } else if model.kind == .photo {
                HStack(spacing: 8) {
                    cropButton
                    Button("Fit", systemImage: "arrow.up.left.and.arrow.down.right", action: resetZoom)
                        .buttonStyle(EditorButtonStyle()).help("Fit photo to the canvas")
                    EditorSlider("Photo zoom", value: $zoom, in: 1...4).frame(minWidth: 46, maxWidth: 120)
                    Text(String(format: "%.1f× Fit", zoom))
                        .font(EditorTheme.helper.monospacedDigit()).foregroundStyle(EditorTheme.secondaryText)
                        .fixedSize()
                    Spacer(minLength: 4)
                    mediaDimensions
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(EditorTheme.canvas)
    }

    private var cropButton: some View {
        Button(model.cropEditing ? "Done" : "Crop", systemImage: model.cropEditing ? "checkmark" : "crop") {
            if !model.cropEditing {
                cropExpanded = true
                inspectorTab = "Global"
            }
            model.toggleCropEditing()
        }
        .buttonStyle(EditorButtonStyle(active: model.cropEditing))
        .disabled(model.draft == nil || model.sourceSize == .zero)
        .help(model.cropEditing ? "Finish editing the crop" : "Show the editable crop rectangle")
        .accessibilityValue(model.cropEditing ? "Crop active" : "")
    }

    private var mediaDimensions: some View {
        Group {
            if model.sourceSize.width > 0, model.sourceSize.height > 0 {
                Text("\(Int(model.sourceSize.width.rounded())) × \(Int(model.sourceSize.height.rounded()))")
                    .font(EditorTheme.helper.monospacedDigit())
                    .foregroundStyle(EditorTheme.secondaryText)
                    .lineLimit(1)
                    .help("Display-oriented source dimensions in pixels")
            }
        }
    }

    private var videoControls: some View {
        VStack(spacing: 5) {
            HStack {
                Button("Play") { model.player?.play() }
                Button("Pause") { model.player?.pause() }
                Slider(value: Binding(get: { model.seconds }, set: { model.seconds = $0; model.player?.seek(to: CMTime(seconds: $0, preferredTimescale: 600)) }), in: 0...max(model.duration, 0.01))
                Text(String(format: "%.1f / %.1f", model.seconds, model.duration)).font(.caption.monospacedDigit())
            }
            HStack {
                Text("In \(model.draft?.videoTrim.startSeconds ?? 0, specifier: "%.2f")")
                Slider(value: Binding(get: { model.draft?.videoTrim.startSeconds ?? 0 }, set: { value in
                    model.change { $0.videoTrim.startSeconds = min(value, ($0.videoTrim.endSeconds ?? model.duration) - 0.05) }
                }), in: 0...max(0.01, (model.draft?.videoTrim.endSeconds ?? model.duration) - 0.05), onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() })
                Text("Out \(model.draft?.videoTrim.endSeconds ?? model.duration, specifier: "%.2f")")
                Slider(value: Binding(get: { model.draft?.videoTrim.endSeconds ?? model.duration }, set: { value in
                    model.change { $0.videoTrim.endSeconds = max(value, $0.videoTrim.startSeconds + 0.05) }
                }), in: min(model.duration, (model.draft?.videoTrim.startSeconds ?? 0) + 0.05)...max(model.duration, 0.05), onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() })
            }.font(.caption)
        }
        .tint(EditorTheme.gold)
        .font(EditorTheme.control)
        .onReceive(Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()) { _ in
            if let seconds = model.player?.currentTime().seconds, seconds.isFinite { model.seconds = seconds }
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            EditorTabs(selection: $inspectorTab, names: ["Global", "Masks"], symbols: ["slider.horizontal.3", "circle.dotted.circle"], primary: true)
                .onChange(of: inspectorTab) { _, tab in
                    model.maskPanelActive = tab == "Masks"
                    if model.maskPanelActive && model.cropEditing { model.toggleCropEditing() }
                    else { model.refresh() }
                }
            if model.draft == nil {
                Text("Import a file to begin.").foregroundStyle(EditorTheme.secondaryText)
            } else if inspectorTab == "Masks" {
                MaskInspector(model: model)
            } else {
                EditorTabs(selection: $inspectorMode, names: ["Easy", "Advanced"])
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if inspectorMode == "Easy" { easyInspector }
                            else { advancedInspector }
                            cropInspector.id("crop")
                            if inspectorMode == "Advanced" {
                                Divider().overlay(EditorTheme.divider)
                                resetTextButton("Reset All Global Adjustments…") { confirmReset = true }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                        .padding(.trailing, 16)
                    }
                    .clipped()
                    .task(id: model.cropEditing) {
                        guard model.cropEditing else { return }
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo("crop", anchor: .bottom)
                    }
                }
                .id(inspectorMode)
            }
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
        .background(EditorTheme.panel)
        .overlay(alignment: .leading) { EditorTheme.divider.frame(width: 1) }
    }

    private func resetZoom() { zoom = 1; pan = .zero }

    private func constrainedPan(_ proposed: CGSize, viewSize: CGSize, imageSize: NSSize) -> CGSize {
        let fit = min(viewSize.width / max(1, imageSize.width), viewSize.height / max(1, imageSize.height))
        let limitX = max(0, (imageSize.width * fit * zoom - viewSize.width) / 2)
        let limitY = max(0, (imageSize.height * fit * zoom - viewSize.height) / 2)
        return CGSize(width: min(limitX, max(-limitX, proposed.width)), height: min(limitY, max(-limitY, proposed.height)))
    }

    private func changeZoom(by delta: CGFloat, at location: CGPoint, viewSize: CGSize) {
        guard model.kind == .photo, let image = model.image else { return }
        let old = zoom
        zoom = min(4, max(1, zoom * exp(Double(delta) * 0.015)))
        let factor = zoom / old
        let proposed = CGSize(width: (pan.width - (location.x - viewSize.width / 2)) * factor + (location.x - viewSize.width / 2),
                              height: (pan.height - (location.y - viewSize.height / 2)) * factor + (location.y - viewSize.height / 2))
        pan = zoom == 1 ? .zero : constrainedPan(proposed, viewSize: viewSize, imageSize: image.size)
    }

    private var easyInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: "water.waves").font(.system(size: 17, weight: .semibold)).foregroundStyle(EditorTheme.focusBlue)
                    Text("Underwater Easy").font(.system(size: 20, weight: .semibold))
                    Spacer()
                    Button { showingEasyHelp.toggle() } label: {
                        Image(systemName: "info.circle").foregroundStyle(EditorTheme.secondaryText)
                    }
                        .buttonStyle(.plain)
                        .help("Easy gives you quick underwater corrections using a few sliders, while Advanced shows the precise color controls behind the result. You can fine-tune in Advanced, and those refinements remain when you return to Easy.")
                        .accessibilityLabel("Underwater Easy information")
                        .popover(isPresented: $showingEasyHelp) {
                            Text("Easy gives you quick underwater corrections using a few sliders, while Advanced shows the precise color controls behind the result. You can fine-tune in Advanced, and those refinements remain when you return to Easy.")
                                .font(EditorTheme.helper).padding(14).frame(width: 290)
                        }
                }
                Text("Quick, natural adjustments for underwater \(model.kind == .video ? "videos" : "photos"). Restore color, balance light, and improve clarity in a few steps.")
                    .font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            easySlider("Water Color", \.waterColor, range: -100...100,
                       description: "Adjust the blue/green cast in the water.")
            easySlider("Color Recovery", \.colorRecovery, range: 0...100,
                       description: "Restore natural colors in the subject and reef.")
            easySlider("Light", \.light, range: -100...100,
                       description: "Brighten and balance the overall exposure.")
            easySlider("Visibility", \.visibility, range: 0...100,
                       description: "Improve clarity and distance by reducing haze.")
            if model.kind == .photo { subjectEnhancement }
            if model.draft?.color.manualDelta.isNeutral == false {
                Text(shownManualHelp ? "Customized in Advanced" : "Manual refinements are preserved when you change Easy controls. Start with Easy and finish with Advanced.")
                    .font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
                    .onAppear { shownManualHelp = true }
            }
            Divider().overlay(EditorTheme.divider)
            resetTextButton("Reset Underwater Easy") { model.change { $0.color.resetEasy() } }
        }
    }

    private var subjectEnhancement: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(EditorTheme.gold)
                Text("Subject Enhancement").font(EditorTheme.control.weight(.semibold))
                Text("Beta").font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
            }
            if let subject = model.easySubject {
                HStack(spacing: 6) {
                    Label("Subject selected", systemImage: "checkmark.circle.fill")
                        .font(EditorTheme.helper).foregroundStyle(EditorTheme.success)
                    Spacer(minLength: 4)
                    Button("Refine in Masks") {
                        model.selectMask(subject.id)
                        inspectorTab = "Masks"
                    }
                    .buttonStyle(EditorButtonStyle())
                    .help("Refine the existing subject mask. Manual local adjustments are preserved.")
                }
                InspectorSliderRow(title: "Enhance Subject", value: String(format: "%+.0f", subject.subjectEnhancement ?? 0),
                    selection: Binding(get: { model.easySubject?.subjectEnhancement ?? 0 }, set: { model.setEnhanceSubject($0) }),
                    range: -100...100, onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() })
                HStack {
                    Text("Depth")
                    Spacer()
                    Button("Reset") { model.setEnhanceSubject(0) }
                        .buttonStyle(.plain).foregroundStyle(EditorTheme.gold)
                        .help("Reset Enhance Subject to zero and keep manual local adjustments")
                        .accessibilityLabel("Reset Enhance Subject")
                    Spacer()
                    Text("Lift")
                }
                .font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
            } else if model.detectingSubject {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Finding subject…").font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
                    Spacer()
                    Button("Stop") { model.cancelSubject() }.buttonStyle(EditorButtonStyle())
                }
            } else {
                Button("Select Subject", systemImage: "viewfinder") { model.detectSubject(easy: true) }
                    .buttonStyle(EditorButtonStyle())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditorTheme.raised.opacity(0.48), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorTheme.divider))
    }

    private var cropInspector: some View {
        inspectorSection("Crop & Rotate", expanded: Binding(get: { cropExpanded }, set: { expanded in
            cropExpanded = expanded
            if !expanded && model.cropEditing { model.toggleCropEditing() }
        }), icon: "crop.rotate", resetHelp: "Reset crop and rotation", reset: {
            model.change { $0.geometry = Geometry() }
        }) {
            Picker("Aspect", selection: Binding(get: { model.draft?.geometry.aspect ?? .original }, set: { value in
                model.change { $0.geometry.aspect = value }
            })) {
                ForEach(CropAspect.allCases, id: \.self) { aspect in Text(aspect.rawValue).tag(aspect) }
            }
            cropButton
            HStack(spacing: 6) {
                Button("Rotate Left", systemImage: "rotate.left") { model.change { $0.geometry.rotateQuarterTurns -= 1 } }
                Button("Rotate Right", systemImage: "rotate.right") { model.change { $0.geometry.rotateQuarterTurns += 1 } }
            }
            .buttonStyle(EditorButtonStyle())
            InspectorSliderRow(title: "Straighten", value: String(format: "%.1f°", model.draft?.geometry.straightenDegrees ?? 0),
                selection: Binding(get: { model.draft?.geometry.straightenDegrees ?? 0 }, set: { value in
                    model.change { $0.geometry.straightenDegrees = value }
                }), range: -20...20, onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() })
        }
    }

    private func easySlider(_ title: String, _ key: WritableKeyPath<EasySettings, Double>, range: ClosedRange<Double>,
                            description: String, endpoints: (String, String)? = nil) -> some View {
        InspectorSliderRow(title: title, value: String(format: "%+.0f", model.draft?.color.easy[keyPath: key] ?? 0),
                           selection: Binding(get: { model.draft?.color.easy[keyPath: key] ?? 0 }, set: { value in
                model.setEasy { $0[keyPath: key] = value.rounded() }
            }), range: range, onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() },
                           description: description, endpoints: endpoints)
    }

    private var advancedInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            let light: [Parameter] = [.exposure, .contrast, .highlights, .shadows, .whites, .blacks]
            advancedSection("Light", resetHelp: "Reset manual Light adjustments", reset: {
                model.change { $0.color.resetManual(light) }
            }) {
                ForEach(light, id: \.self) { advancedSlider($0) }
            }
            let color: [Parameter] = [.temperature, .tint, .saturation, .vibrance]
            advancedSection("Color", resetHelp: "Reset manual Color adjustments", reset: {
                model.change { $0.color.resetManual(color) }
            }) {
                ForEach(color, id: \.self) { advancedSlider($0) }
            }
            let mixer = Array(Parameter.allCases.dropFirst(10).prefix(24))
            advancedSection("Color Mixer", resetHelp: "Reset all manual Color Mixer adjustments", reset: {
                model.change { $0.color.resetManual(mixer) }
            }) {
                MixerBandPicker(selection: $selectedBand)
                ForEach(mixer[(selectedBand * 3)..<(selectedBand * 3 + 3)], id: \.self) { advancedSlider($0, mixer: true) }
            }
            if (model.draft?.rendererVersion ?? 1) >= 5 {
                advancedSection("Visibility", resetHelp: "Reset manual Visibility adjustments", reset: {
                    model.change { $0.color.resetManual([.clarity, .dehaze]) }
                }) {
                    advancedSlider(.clarity)
                    advancedSlider(.dehaze)
                }
            }
            if (model.draft?.rendererVersion ?? 1) >= 4 {
                advancedSection("Detail", resetHelp: "Reset Detail controls", reset: {
                    model.change { $0.detail = TechnicalDetail() }
                }) {
                    Toggle("Auto protection", isOn: Binding(
                        get: { model.draft?.detail.autoProtection ?? true },
                        set: { value in model.change { var detail = $0.detail; detail.autoProtection = value; $0.detail = detail } }
                    ))
                    .toggleStyle(.switch).help("Apply measured noise protection when the grade would reveal source noise.")
                    detailSlider("Color Noise", \.colorNoise)
                    detailSlider("Luminance Noise", \.luminanceNoise)
                    if (model.draft?.rendererVersion ?? 1) >= 6 { detailSlider("Sharpening", \.sharpening) }
                    if model.draft?.noiseAnalysis == nil {
                        Text("Auto protection is waiting for source analysis. Manual Detail controls work now.")
                            .font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func detailSlider(_ title: String, _ key: WritableKeyPath<TechnicalDetail, Double>) -> some View {
        InspectorSliderRow(title: title, value: String(format: "%.0f", model.draft?.detail[keyPath: key] ?? 0),
                           selection: Binding(get: { model.draft?.detail[keyPath: key] ?? 0 }, set: { value in
                model.change { var detail = $0.detail; detail[keyPath: key] = value.rounded(); $0.detail = detail }
            }), range: 0...100, onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() })
    }

    private func advancedSlider(_ parameter: Parameter, mixer: Bool = false) -> some View {
        InspectorSliderRow(title: mixer ? String(parameter.title.split(separator: " ").last ?? "") : parameter.title,
                           value: parameter == .exposure ? String(format: "%+.2f", model.draft?.color.effective[parameter] ?? 0) : String(format: "%+.0f", model.draft?.color.effective[parameter] ?? 0),
                           selection: Binding(get: { model.draft?.color.effective[parameter] ?? 0 }, set: { value in
                model.change { $0.color.setEffective(parameter, to: value) }
            }), range: parameter.limits, onEditingChanged: { editing in editing ? model.beginGesture() : model.endGesture() },
                           accessibilityLabel: parameter.title,
                           onLabelDoubleClick: { model.change { $0.color.setEffective(parameter, to: $0.color.base[parameter]) } },
                           hueBand: mixer && parameter.rawValue.hasSuffix("Hue") ? selectedBand : nil)
    }

    private func advancedSection<Content: View>(_ title: String, resetHelp: String, reset: @escaping () -> Void,
                                                 @ViewBuilder content: () -> Content) -> some View {
        inspectorSection(title, expanded: Binding(get: { !collapsedAdvanced.contains(title) }, set: { expanded in
            if expanded { collapsedAdvanced.remove(title) }
            else { collapsedAdvanced.insert(title) }
        }), resetHelp: resetHelp, reset: reset, content: content)
    }

    private func inspectorSection<Content: View>(_ title: String, expanded: Binding<Bool>, icon: String? = nil,
                                                  resetHelp: String, reset: @escaping () -> Void,
                                                  @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(EditorTheme.divider)
            HStack(spacing: 4) {
                Button { expanded.wrappedValue.toggle() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold)).frame(width: 12)
                            .foregroundStyle(EditorTheme.secondaryText)
                        if let icon { Image(systemName: icon).font(EditorTheme.control) }
                        Text(title).font(EditorTheme.heading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(title)
                .accessibilityValue(expanded.wrappedValue ? "Expanded" : "Collapsed")
                Button(resetHelp, systemImage: "arrow.counterclockwise", action: reset)
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .font(EditorTheme.control).foregroundStyle(EditorTheme.gold)
                    .frame(width: 28, height: 28).help(resetHelp)
            }
            if expanded.wrappedValue { content() }
        }
        .font(EditorTheme.control)
        .foregroundStyle(EditorTheme.primaryText)
        .tint(EditorTheme.gold)
    }

    private func resetTextButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: "arrow.counterclockwise")
            .font(EditorTheme.control).frame(maxWidth: .infinity, alignment: .leading) }
            .buttonStyle(.plain).foregroundStyle(EditorTheme.gold).padding(.vertical, 4)
            .help(title)
    }
}

struct MixerBandPicker: View {
    @Binding var selection: Int
    private let names = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
    private let colors: [Color] = [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<8, id: \.self) { index in
                Button { selection = index } label: {
                    Circle().fill(colors[index]).frame(width: 22, height: 22)
                        .padding(3)
                        .overlay(Circle().stroke(selection == index ? Color.white : .clear, lineWidth: 2))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.plain).help(names[index]).accessibilityLabel(names[index])
                    .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
    }
}

enum EditorTheme {
    static let canvas = Color(red: 11 / 255, green: 11 / 255, blue: 10 / 255)
    static let toolbar = Color(red: 0.106, green: 0.11, blue: 0.11)
    static let panel = Color(red: 0.063, green: 0.067, blue: 0.067)
    static let raised = Color(red: 41 / 255, green: 44 / 255, blue: 43 / 255)
    static let rail = Color(white: 0.25)
    static let primaryText = Color(red: 246 / 255, green: 242 / 255, blue: 233 / 255)
    static let secondaryText = Color(red: 174 / 255, green: 179 / 255, blue: 174 / 255)
    static let gold = Color(red: 199 / 255, green: 166 / 255, blue: 106 / 255)
    static let pacific = Color(red: 45 / 255, green: 112 / 255, blue: 143 / 255)
    static let focusBlue = Color(red: 116 / 255, green: 184 / 255, blue: 212 / 255)
    static let success = Color(red: 122 / 255, green: 205 / 255, blue: 179 / 255)
    static let divider = Color.white.opacity(0.12)
    static let heading = Font.system(size: 15, weight: .semibold)
    static let control = Font.system(size: 13, weight: .medium)
    static let value = Font.system(size: 13, weight: .medium).monospacedDigit()
    static let helper = Font.system(size: 12, weight: .regular)
}

struct EditorButtonStyle: ButtonStyle {
    var active = false
    var primary = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    init(active: Bool = false, primary: Bool = false) {
        self.active = active
        self.primary = primary
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(EditorTheme.control)
            .foregroundStyle(primary ? EditorTheme.canvas : EditorTheme.primaryText)
            .padding(.horizontal, 8)
            .frame(minHeight: primary ? 32 : 28)
            .background(primary ? EditorTheme.gold : active ? EditorTheme.pacific : EditorTheme.raised,
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(hovered && isEnabled ? Color.white.opacity(0.30) : EditorTheme.divider)
                    .allowsHitTesting(false)
            }
            .brightness(configuration.isPressed ? -0.07 : hovered && isEnabled ? 0.035 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}

struct EditorTabs: View {
    @Binding var selection: String
    let names: [String]
    var symbols: [String] = []
    var primary = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(names.indices, id: \.self) { index in
                let name = names[index]
                Button { selection = name } label: {
                    HStack(spacing: 7) {
                        if symbols.indices.contains(index) { Image(systemName: symbols[index]) }
                        Text(name)
                    }
                    .font(EditorTheme.control)
                    .foregroundStyle(selection == name && primary ? EditorTheme.gold : EditorTheme.primaryText)
                    .frame(maxWidth: .infinity, minHeight: primary ? 34 : 28)
                    .background {
                        if !primary && selection == name { RoundedRectangle(cornerRadius: 7).fill(EditorTheme.pacific) }
                    }
                    .overlay(alignment: .bottom) {
                        if primary && selection == name { EditorTheme.gold.frame(height: 2) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityAddTraits(selection == name ? .isSelected : [])
            }
        }
        .padding(primary ? 0 : 3)
        .background(EditorTheme.raised.opacity(0.82))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct InspectorSliderRow: View {
    let title: String
    let value: String
    let selection: Binding<Double>
    let range: ClosedRange<Double>
    let onEditingChanged: (Bool) -> Void
    var accessibilityLabel: String? = nil
    var description: String? = nil
    var endpoints: (String, String)? = nil
    var onLabelDoubleClick: (() -> Void)? = nil
    var hueBand: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(EditorTheme.control)
                    .onTapGesture(count: 2) { onLabelDoubleClick?() }
                Spacer()
                Text(value).font(EditorTheme.value)
            }
            .foregroundStyle(EditorTheme.primaryText)
            EditorSlider(accessibilityLabel ?? title, value: selection, in: range,
                         hueBand: hueBand, onEditingChanged: onEditingChanged)
            if let endpoints {
                HStack { Text(endpoints.0); Spacer(); Text(endpoints.1) }
                    .font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
            }
            if let description {
                Text(description).font(EditorTheme.helper).foregroundStyle(EditorTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// AppKit owns tracking, keyboard input, accessibility and the knob. Only the rail is custom.
struct EditorSlider: NSViewRepresentable {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let hueBand: Int?
    let onEditingChanged: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, value: Binding<Double>, in range: ClosedRange<Double>,
         hueBand: Int? = nil, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
        self.label = label
        self._value = value
        self.range = range
        self.hueBand = hueBand
        self.onEditingChanged = onEditingChanged
    }

    func makeNSView(context: Context) -> NativeSlider {
        NativeSlider()
    }

    func updateNSView(_ slider: NativeSlider, context: Context) {
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        if slider.doubleValue != clamped { slider.doubleValue = clamped }
        slider.isEnabled = isEnabled
        slider.setAccessibilityLabel(label)
        slider.editingChanged = onEditingChanged
        slider.valueChanged = { value = $0 }
        if let rail = slider.cell as? RailCell, rail.hueBand != hueBand {
            rail.hueBand = hueBand
            slider.needsDisplay = true
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NativeSlider, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 120, height: 20)
    }

    final class NativeSlider: NSSlider {
        var editingChanged: ((Bool) -> Void)?
        var valueChanged: ((Double) -> Void)?

        override init(frame: NSRect) {
            super.init(frame: frame)
            cell = RailCell()
            isContinuous = true
            target = self
            action = #selector(valueDidChange)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func valueDidChange() { valueChanged?(doubleValue) }

        override func mouseDown(with event: NSEvent) {
            guard isEnabled else { return }
            let editingChanged = editingChanged
            editingChanged?(true)
            defer { editingChanged?(false) }
            super.mouseDown(with: event)
        }
    }

    private final class RailCell: NSSliderCell {
        var hueBand: Int?
        private static let hues: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen,
                                              .systemCyan, .systemBlue, .systemPurple, .systemPink]

        override func drawBar(inside rect: NSRect, flipped: Bool) {
            guard rect.width > 0 else { return }
            let rail = NSRect(x: rect.minX, y: rect.midY - 2, width: rect.width, height: 4)
            let knob = knobRect(flipped: flipped)
            let clip = NSBezierPath(rect: rail)
            clip.appendRect(knob)
            clip.windingRule = .evenOdd
            NSGraphicsContext.saveGraphicsState()
            clip.addClip()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let shape = NSBezierPath(roundedRect: rail, xRadius: 2, yRadius: 2)
            if let hueBand {
                let colors = [Self.hues[(hueBand + 7) % 8], Self.hues[hueBand], Self.hues[(hueBand + 1) % 8]]
                NSGradient(colors: colors)?.draw(in: shape, angle: 0)
                return
            }
            NSColor(EditorTheme.rail).setFill()
            shape.fill()
            let base = minValue < 0 && maxValue > 0 ? 0 : minValue
            guard doubleValue != base else { return }
            let start = rail.minX + rail.width * (base - minValue) / (maxValue - minValue)
            let end = min(rail.maxX, max(rail.minX, knob.midX))
            guard abs(end - start) > 0.5 else { return }
            NSColor(EditorTheme.gold).setFill()
            NSBezierPath(roundedRect: NSRect(x: min(start, end), y: rail.minY, width: abs(end - start), height: rail.height),
                         xRadius: 2, yRadius: 2).fill()
        }
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { AVPlayerView() }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player; view.controlsStyle = .none }
}

struct MediaThumbnail: View {
    let path: String
    let kind: MediaKind
    @State private var image: NSImage?
    @MainActor private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: kind == .video ? "film" : "photo").resizable().scaledToFit().padding(12) }
        }
        .frame(width: 108, height: 68)
        .background(.black.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
        .task(id: path) {
            if let cached = Self.cache.object(forKey: path as NSString) { image = cached; return }
            let url = URL(fileURLWithPath: path)
            let cg = await Task.detached(priority: .utility) { await MediaIO.thumbnailCGImage(url: url, kind: kind) }.value
            if let cg {
                let loaded = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                Self.cache.setObject(loaded, forKey: path as NSString)
                image = loaded
            }
        }
    }
}
