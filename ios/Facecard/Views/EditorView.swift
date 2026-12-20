import SwiftUI
import SwiftData

struct EditorView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("interfaceGender") private var gender: InterfaceGender = .female
    @AppStorage("autoInterface") private var autoInterface = true
    @AppStorage("genderTipShown") private var genderTipShown = false
    @State private var confirmDelete = false
    @State private var showTip = false
    @State private var zoom = CanvasZoom()
    @State private var zoomAtGestureStart: CanvasZoom?
    @State private var canvasSize: CGSize = .zero
    @State private var autoZoomed = false
    @State private var rezoomAfterAnalysis = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            canvas
            if let tool = model.activeTool {
                ToolPanel(model: model, tool: tool, choose: choose)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                toolTray.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .overlay(alignment: .top) { if showTip { genderTip.padding(.top, 58) } }
        .overlay(alignment: .bottom) {
            if let t = model.toast { Toast(text: t).padding(.bottom, 140).transition(.opacity) }
        }
        .animation(.snappy(duration: 0.25), value: model.activeTool)
        .animation(.easeInOut, value: model.toast)
        .animation(.snappy(duration: 0.3), value: model.aiJob)
        .task {
            await model.analyze()
            autoZoom(animated: autoZoomed)
            if let detected = await model.detectInterface(auto: autoInterface), detected != gender {
                withAnimation(.snappy) { gender = detected }
            }
            if !genderTipShown { withAnimation { showTip = true }; genderTipShown = true }
        }
        .onChange(of: model.image.size) { _, _ in rezoomAfterAnalysis = true }
        .onChange(of: model.isAnalyzing) { _, analyzing in
            if !analyzing && rezoomAfterAnalysis { rezoomAfterAnalysis = false; autoZoom(animated: true) }
        }
        .confirmationDialog("Delete this project?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Project", role: .destructive) { deleteProject() }
        } message: { Text("The photo in your Photos library is not affected.") }
        .statusBarHidden(false)
    }

    // MARK: Top bar

    @ViewBuilder private var topBar: some View {
        HStack(spacing: 10) {
            if let tool = model.activeTool {
                Color.clear.frame(width: 72, height: 44)
                Spacer()
                Text(tool.title).font(.system(size: 17, weight: .semibold))
                Spacer()
            } else {
                CircleIconButton(symbol: "chevron.left") { close() }.accessibilityLabel("Back")
                HStack(spacing: 0) {
                    Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44) }
                        .disabled(!model.history.canUndo).accessibilityLabel("Undo")
                    Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 44, height: 44) }
                        .disabled(!model.history.canRedo).accessibilityLabel("Redo")
                }
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.black)
                .background(Capsule().fill(.white))
                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.5))
                Spacer()
                moreMenu
            }
            Button { Task { await model.saveToPhotos() } } label: {
                Text("Save").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 16).frame(minWidth: 72, minHeight: 44)
                    .background(Capsule().fill(.white))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var moreMenu: some View {
        Menu {
            Picker("Interface", selection: Binding(get: { gender }, set: { g in
                gender = g
                model.project.interfaceGender = g.rawValue
            })) {
                ForEach(InterfaceGender.allCases) { Label("\($0.rawValue) interface", systemImage: $0 == .female ? "figure.dress.line.vertical.figure" : "figure.stand").tag($0) }
            }
            ShareLink(item: Image(uiImage: model.image), preview: SharePreview("Facecard edit", image: Image(uiImage: model.image))) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button { model.startOver() } label: { Label("Start Over", systemImage: "arrow.counterclockwise") }
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Project", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white))
                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.5))
        }
        .accessibilityLabel("More")
    }

    // MARK: Canvas

    private var canvas: some View {
        GeometryReader { geo in
            let img = model.displayImage
            let frame = zoom.imageRect(imageSize: img.size, canvas: geo.size)
            ZStack(alignment: .topLeading) {
                Theme.background
                ZoomedImage(image: img, frame: frame)
                if model.activeTool != nil {
                    healMarkers(in: frame)
                }
                if model.aiJob != nil {
                    AIWorkingSweep(face: model.analysis.face?.boundingBox, imageRect: frame)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onAppear { canvasSize = geo.size; if !autoZoomed { autoZoom(animated: false) } }
            .onChange(of: geo.size) { _, new in
                let first = canvasSize == .zero
                canvasSize = new
                if first { autoZoom(animated: false) }
            }
            .onTapGesture(count: 2) { toggleZoom() }
            .onTapGesture(coordinateSpace: .local) { p in
                guard model.activeTool == .retouch, model.selected == .retouch(.heal),
                      let n = ImageMath.normalizedPoint(p, inImageRect: frame) else { return }
                model.addHealSpot(n)
            }
            .simultaneousGesture(panGesture(imageSize: img.size, canvas: geo.size))
            .simultaneousGesture(pinchGesture(imageSize: img.size, canvas: geo.size))
            .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 12, perform: {}, onPressingChanged: { pressing in
                if model.activeTool == nil { model.comparing = pressing }
            })
            .overlay { if let msg = model.busyMessage { BusyOverlay(message: msg) } }
            .overlay(alignment: .top) {
                if let err = model.errorMessage {
                    ErrorBanner(text: err) { model.errorMessage = nil }
                        .padding(12)
                        .padding(.top, model.activeTool != nil ? 56 : 0)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if model.comparing { Text(model.activeTool == nil ? "Original" : "Before")
                    .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(0.9))).padding(14) }
            }
            .overlay { if model.activeTool != nil { canvasControls } }
        }
        .clipped()
    }

    // MARK: Zoom

    private func panGesture(imageSize: CGSize, canvas: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                let start = zoomAtGestureStart ?? zoom
                if zoomAtGestureStart == nil { zoomAtGestureStart = zoom }
                let r = start.imageRect(imageSize: imageSize, canvas: canvas)
                guard r.width > 0, r.height > 0 else { return }
                var next = start
                next.focus = CGPoint(x: start.focus.x - v.translation.width / r.width,
                                     y: start.focus.y - v.translation.height / r.height)
                zoom = next.clamped(imageSize: imageSize, canvas: canvas)
            }
            .onEnded { _ in zoomAtGestureStart = nil }
    }

    private func pinchGesture(imageSize: CGSize, canvas: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { v in
                let start = zoomAtGestureStart ?? zoom
                if zoomAtGestureStart == nil { zoomAtGestureStart = zoom }
                var next = start
                next.zoom = min(CanvasZoom.maxZoom, max(1, start.zoom * v.magnification))
                zoom = next.clamped(imageSize: imageSize, canvas: canvas)
            }
            .onEnded { _ in zoomAtGestureStart = nil }
    }

    /// Fills the canvas and centres the face, like the opening view in Facetune.
    private func autoZoom(animated: Bool) {
        guard canvasSize.width > 0 else { return }
        let target = CanvasZoom.auto(imageSize: model.image.size, canvas: canvasSize, face: model.analysis.face?.boundingBox)
        if animated { withAnimation(.snappy(duration: 0.35)) { zoom = target } } else { zoom = target }
        autoZoomed = true
    }

    /// Double tap: whole photo ↔ face view.
    private func toggleZoom() {
        if zoom.zoom > 1.01 {
            withAnimation(.snappy(duration: 0.3)) { zoom = CanvasZoom() }
        } else {
            autoZoom(animated: true)
            if zoom.zoom <= 1.01 { withAnimation(.snappy(duration: 0.3)) { zoom = CanvasZoom(zoom: 2, focus: zoom.focus) } }
        }
    }

    private func healMarkers(in frame: CGRect) -> some View {
        ForEach(Array(model.healSpots.enumerated()), id: \.offset) { _, p in
            Circle().stroke(.white, lineWidth: 2).frame(width: 26, height: 26)
                .shadow(radius: 2)
                .position(x: frame.minX + p.x * frame.width, y: frame.minY + (1 - p.y) * frame.height)
                .allowsHitTesting(false)
        }
    }

    private var canvasControls: some View {
        VStack {
            HStack {
                Spacer()
                OverlayButton(symbol: "eraser") { model.resetSelection() }.accessibilityLabel("Reset")
            }
            Spacer()
            HStack(alignment: .center) {
                if let job = model.aiJob {
                    AIProgressPill(job: job) { model.cancelAI() }
                        .frame(maxWidth: .infinity)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    Color.clear.frame(width: 44, height: 44)
                    Spacer()
                    if model.activeTool?.usesStrength == true, model.selected != .original {
                        StrengthPicker(value: model.strength) { model.setStrength($0) }
                    }
                    Spacer()
                }
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white.opacity(0.92)))
                    .onLongPressGesture(minimumDuration: 0, maximumDistance: 40, perform: {}, onPressingChanged: { model.comparing = $0 })
                    .accessibilityLabel("Hold to compare")
            }
        }
        .padding(12)
    }

    // MARK: Tool tray

    private var toolTray: some View {
        VStack(spacing: 6) {
            Capsule().fill(Color.black.opacity(0.15)).frame(width: 36, height: 5).padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ToolKind.tray(for: gender)) { tool in
                        Button { model.open(tool) } label: { ToolButton(tool: tool) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.tray.ignoresSafeArea(edges: .bottom))
    }

    private var genderTip: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.left.arrow.right.circle").font(.system(size: 30)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(gender.rawValue) tools picked for this photo").font(.system(size: 16, weight: .semibold))
                Text("Tap ••• to switch if they don't fit. Pinch to zoom, double-tap to see the whole photo.")
                    .font(.system(size: 14)).foregroundStyle(.black.opacity(0.7))
            }
            Spacer(minLength: 0)
            Button { withAnimation { showTip = false } } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.gray)
                    .frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.06)))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Dismiss tip")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
        .task { try? await Task.sleep(for: .seconds(6)); withAnimation { showTip = false } }
    }

    // MARK: Actions

    private func choose(_ option: ToolOption) {
        model.select(option)
    }

    private func close() {
        try? context.save()
        dismiss()
    }

    private func deleteProject() {
        ImageStore.shared.delete(model.project.allFiles)
        context.delete(model.project)
        try? context.save()
        dismiss()
    }
}

struct ToolButton: View {
    let tool: ToolKind
    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: tool.symbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.black.opacity(0.85))
                    .frame(width: 48, height: 40)
                if tool.isAI {
                    Image(systemName: "sparkle").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.brand)
                        .offset(x: 2, y: -2)
                }
            }
            Text(tool.title).font(.system(size: 12)).foregroundStyle(.black.opacity(0.8)).lineLimit(1)
        }
        .frame(width: 76, height: 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct OverlayButton: View {
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white.opacity(0.92)))
        }
        .buttonStyle(.plain)
    }
}

struct StrengthPicker: View {
    let value: Strength
    let onChange: (Strength) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Strength.allCases) { s in
                Button { onChange(s) } label: {
                    Text(s.label)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(s == value ? .black : .white)
                        .frame(width: 40, height: 36)
                        .background(Circle().fill(s == value ? .white : .clear).frame(width: 34, height: 34))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Strength \(s.label)")
            }
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.35)))
        .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1))
    }
}

struct BusyOverlay: View {
    let message: String
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(message).font(.system(size: 16, weight: .semibold))
            }
        }
        .transition(.opacity)
    }
}

struct ErrorBanner: View {
    let text: String
    let close: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.system(size: 14)).foregroundStyle(.black).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.gray).frame(width: 32, height: 32) }
                .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
    }
}

/// Floating pill over the photo while an AI edit runs: ring, step, percent and Cancel.
struct AIProgressPill: View {
    let job: AIJob
    let cancel: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let f = AIJob.fraction(elapsed: ctx.date.timeIntervalSince(job.started))
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(.black.opacity(0.1), lineWidth: 4)
                    Circle().trim(from: 0, to: f)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AIJob.stage(for: f, option: job.option))
                        .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text("\(Int(f * 100))% · usually 10–20 s")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                }
                Spacer(minLength: 4)
                Button("Cancel", action: cancel)
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Capsule().fill(.black.opacity(0.06)).frame(height: 36))
                    .buttonStyle(.plain)
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.95)))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(AIJob.stage(for: f, option: job.option)) \(Int(f * 100)) percent")
        }
    }
}

/// A soft band of light that sweeps over the face while the AI works; the photo stays visible.
struct AIWorkingSweep: View {
    let face: CGRect?
    let imageRect: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        let area = sweepArea
        ZStack(alignment: .top) {
            Rectangle().fill(.black.opacity(0.06))
                .frame(width: imageRect.width, height: imageRect.height)
                .position(x: imageRect.midX, y: imageRect.midY)
            if !reduceMotion {
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(width: area.width, height: area.height * 0.28)
                    .position(x: area.midX, y: area.minY - area.height * 0.15 + phase * area.height * 1.3)
                    .mask(Ellipse().frame(width: area.width, height: area.height).position(x: area.midX, y: area.midY))
                    .onAppear {
                        withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: false)) { phase = 1 }
                    }
            }
        }
    }

    /// The face (padded) in view space, or the middle of the photo when there's no face.
    private var sweepArea: CGRect {
        guard let f = face, f.width > 0 else { return imageRect.insetBy(dx: imageRect.width * 0.15, dy: imageRect.height * 0.15) }
        let r = CGRect(x: imageRect.minX + f.minX * imageRect.width,
                       y: imageRect.minY + (1 - f.maxY) * imageRect.height,
                       width: f.width * imageRect.width, height: f.height * imageRect.height)
        return r.insetBy(dx: -r.width * 0.35, dy: -r.height * 0.45)
    }
}

/// Draws the photo at `frame` (canvas coordinates). Uses `position`, which keeps the view the
/// size of the canvas; an oversized frame plus `offset` would make the stack wider than the
/// canvas and SwiftUI would re-centre it, shifting the photo sideways.
struct ZoomedImage: View {
    let image: UIImage
    let frame: CGRect

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}
