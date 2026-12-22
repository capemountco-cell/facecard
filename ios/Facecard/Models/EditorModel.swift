import SwiftUI
import CoreImage
import SwiftData
import Observation

@MainActor
@Observable
final class EditorModel {
    let project: EditProject
    let original: UIImage
    private(set) var history: EditHistory<UIImage>
    var image: UIImage { history.current }

    // Analysis of the committed image
    private(set) var analysis = FaceAnalyzer.Result()
    private(set) var isAnalyzing = false

    // Active tool session
    var activeTool: ToolKind?
    var selected: ToolOption = .original
    var strength: Strength = .c
    var adjustments = Adjustments()
    var activeAdjustKey: Adjustments.Key = .brightness
    var healSpots: [CGPoint] = []
    var preview: UIImage?
    var thumbnails: [ToolOption: UIImage] = [:]
    var aiResults: [ToolOption: UIImage] = [:]
    var faceThumb: UIImage?

    var busyMessage: String?
    /// The AI edit in flight, shown as a progress pill over the (still visible) photo.
    private(set) var aiJob: AIJob?
    var isBusy: Bool { busyMessage != nil || aiJob != nil }
    var errorMessage: String?
    var toast: String?
    var comparing = false

    private var renderGeneration = 0
    private var aiTask: Task<Void, Never>?
    private let store: ImageStore
    private let ai = AIClient()

    init(project: EditProject, original: UIImage, current: UIImage, store: ImageStore = .shared) {
        self.project = project
        self.original = original
        self.history = EditHistory(current, limit: 20)
        self.store = store
    }

    /// Image shown in the canvas.
    var displayImage: UIImage {
        if comparing { return activeTool == nil ? original : image }
        if activeTool != nil, let preview { return preview }
        return image
    }

    var hasPendingChange: Bool {
        guard activeTool != nil else { return false }
        if activeTool == .adjustments { return !adjustments.isIdentity }
        if case .retouch(.heal) = selected { return !healSpots.isEmpty }
        if case .crop(.original) = selected { return false }
        return selected != .original && preview != nil
    }

    // MARK: Analysis

    func analyze() async {
        guard let cg = image.cgImage else { return }
        isAnalyzing = true
        analysis = await FaceAnalyzer.analyze(cg)
        isAnalyzing = false
        faceThumb = Self.faceCrop(image, face: analysis.face, side: 160)
    }

    /// Decides the tool set for this photo: the one saved on the project, otherwise
    /// what the server suggests for the main face. Returns nil when undecided.
    func detectInterface(auto: Bool) async -> InterfaceGender? {
        if let saved = project.interfaceGender.flatMap(InterfaceGender.init(rawValue:)) { return saved }
        guard auto, analysis.face != nil,
              let crop = Self.faceCrop(image, face: analysis.face, side: 384),
              let result = await ai.classify(faceCrop: crop)?.interface else { return nil }
        project.interfaceGender = result.rawValue
        return result
    }

    func input(for img: UIImage) -> EditInput {
        EditInput(image: img.ciImageUp ?? CIImage(), face: analysis.face, personMask: analysis.personMask,
                  hairMask: analysis.hairMask, healSpots: healSpots)
    }

    // MARK: Tool lifecycle

    func open(_ tool: ToolKind) {
        aiTask?.cancel()
        activeTool = tool
        preview = nil
        thumbnails = [:]
        aiResults = [:]
        healSpots = []
        adjustments = Adjustments()
        strength = .c
        errorMessage = nil
        selected = tool == .adjustments ? .adjust(.brightness) : (tool == .crop ? .crop(.original) : .original)
        if tool == .adjustments { activeAdjustKey = .brightness }
        if let err = EffectEngine.requirementError(tool: tool, input: input(for: image)), !isAnalyzing {
            errorMessage = err.errorDescription
        }
        Task { await buildThumbnails() }
    }

    /// Stops the AI edit in flight and goes back to the unedited photo.
    func cancelAI() {
        aiTask?.cancel()
        aiJob = nil
        selected = .original
        preview = nil
    }

    func close() {
        aiTask?.cancel()
        aiJob = nil
        activeTool = nil
        preview = nil
        busyMessage = nil
        thumbnails = [:]
        aiResults = [:]
        healSpots = []
    }

    func select(_ option: ToolOption) {
        guard let tool = activeTool else { return }
        if case .adjust(let key) = option { activeAdjustKey = key; selected = option; return }
        selected = option
        errorMessage = nil
        if case .ai(let effect, let name) = option {
            if let cached = aiResults[option] { preview = cached; return }
            runAI(effect: effect, option: name, key: option, toolTitle: tool.title)
            return
        }
        aiTask?.cancel(); busyMessage = nil; aiJob = nil
        if let err = EffectEngine.requirementError(tool: tool, input: input(for: image)), option != .original {
            errorMessage = err.errorDescription
        }
        renderPreview()
    }

    func setStrength(_ s: Strength) {
        strength = s
        renderPreview()
        Task { await buildThumbnails() }
    }

    func setAdjustment(_ value: Double) {
        adjustments[activeAdjustKey] = value
        renderPreview()
    }

    func addHealSpot(_ p: CGPoint) {
        healSpots.append(p)
        if selected != .retouch(.heal) { selected = .retouch(.heal) }
        renderPreview()
    }

    func undoHealSpot() {
        _ = healSpots.popLast()
        renderPreview()
    }

    /// Clears the current selection (eraser button).
    func resetSelection() {
        aiTask?.cancel(); busyMessage = nil; aiJob = nil
        healSpots = []
        adjustments = Adjustments()
        if activeTool == .adjustments { renderPreview(); return }
        selected = activeTool == .crop ? .crop(.original) : .original
        preview = nil
    }

    private func renderPreview() {
        guard let tool = activeTool else { return }
        renderGeneration += 1
        let gen = renderGeneration
        let option = selected, level = strength.level, adj = adjustments
        let inp = input(for: image)
        if tool == .adjustments ? adj.isIdentity : option == .original { preview = nil; return }
        Task.detached(priority: .userInitiated) {
            let out = EffectEngine.apply(option, level: level, adjustments: adj, to: inp)
            let ui = Renderer.shared.uiImage(out)
            await MainActor.run {
                guard gen == self.renderGeneration else { return }
                self.preview = ui
            }
        }
    }

    private func buildThumbnails() async {
        guard let tool = activeTool, !tool.isAI, tool != .crop, tool != .adjustments else { return }
        let small = image.normalized(maxEdge: 520)
        let inp = EditInput(image: small.ciImageUp ?? CIImage(), face: analysis.face, personMask: analysis.personMask,
                            hairMask: analysis.hairMask, healSpots: [])
        let level = strength.level
        let face = analysis.face
        let options = ToolCatalog.options(for: tool)
        let result: [ToolOption: UIImage] = await Task.detached(priority: .utility) {
            var out: [ToolOption: UIImage] = [:]
            for o in options {
                let ci = EffectEngine.apply(o, level: level, to: inp)
                if let ui = Renderer.shared.uiImage(ci) { out[o] = EditorModel.faceCrop(ui, face: face, side: 150) }
            }
            return out
        }.value
        if activeTool == tool { thumbnails = result }
    }

    nonisolated static func faceCrop(_ img: UIImage, face: FaceGeometry?, side: CGFloat) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let size = CGSize(width: cg.width, height: cg.height)
        let rect = ImageMath.faceSquare(face: face?.boundingBox, size: size).integral
        guard let c = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: c).normalized(maxEdge: side)
    }

    private func runAI(effect: String, option: String, key: ToolOption, toolTitle: String) {
        aiTask?.cancel()
        preview = nil
        let job = AIJob(option: option, key: key)
        aiJob = job
        let source = image
        aiTask = Task {
            do {
                let raw = try await ai.edit(source, effect: effect, option: option)
                guard !Task.isCancelled else { return }
                // Keep every pixel outside the edited feature identical to the original.
                let face = analysis.face
                let result = await Task.detached(priority: .userInitiated) {
                    AIComposite.compose(original: source, result: raw, face: face, effect: effect, option: option)
                }.value
                guard !Task.isCancelled else { return }
                aiResults[key] = result
                if aiJob?.id == job.id { aiJob = nil }
                if selected == key { preview = result; showToast("\(option) applied") }
            } catch is CancellationError {
                if aiJob?.id == job.id { aiJob = nil }
            } catch let e as URLError where e.code == .cancelled {
                if aiJob?.id == job.id { aiJob = nil }
            } catch {
                guard !Task.isCancelled else { return }
                if aiJob?.id == job.id { aiJob = nil }
                errorMessage = error.localizedDescription
                if selected == key { selected = .original }
            }
        }
    }

    // MARK: Commit

    func apply() {
        guard let tool = activeTool else { return }
        if hasPendingChange, let p = preview {
            history.push(p)
            project.record(tool: tool.title, option: selected.labelForTile)
            persist()
            Task { await analyze() }
        }
        close()
    }

    func undo() {
        guard history.undo() != nil else { return }
        persist(); Task { await analyze() }
    }

    func redo() {
        guard history.redo() != nil else { return }
        persist(); Task { await analyze() }
    }

    func startOver() {
        history.push(original)
        persist(); Task { await analyze() }
    }

    func persist() {
        do {
            try store.save(image, name: project.currentFile)
            try store.save(ImageStore.thumbnail(of: image), name: project.thumbnailFile, quality: 0.85)
            project.updatedAt = .now
        } catch {
            errorMessage = "Couldn't save your edit: \(error.localizedDescription)"
        }
    }

    /// Commits any pending tool change, then saves to the Photos library.
    func saveToPhotos() async {
        if activeTool != nil { apply() }
        busyMessage = "Saving…"
        do {
            try await PhotoLibrary.saveToPhotos(image)
            project.savedToPhotosAt = .now
            busyMessage = nil
            showToast("Saved to Photos")
        } catch {
            busyMessage = nil
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if toast == text { toast = nil }
        }
    }
}

/// One AI edit in flight. Progress is estimated: the server replies in one go.
struct AIJob: Identifiable, Equatable {
    let id = UUID()
    let option: String
    let key: ToolOption
    let started = Date()

    /// Eases towards 95 % (about 80 % after 8 s); the result jumps it to 100 %.
    static func fraction(elapsed t: TimeInterval) -> Double {
        guard t > 0 else { return 0 }
        return 0.95 * (1 - exp(-t / 5))
    }

    static func stage(for fraction: Double, option: String) -> String {
        if fraction < 0.08 { return "Uploading photo…" }
        if fraction < 0.88 { return "Applying \(option)…" }
        return "Finishing…"
    }
}
