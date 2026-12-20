import SwiftUI

/// Bottom panel shown while a tool is open: options, optional slider, Cancel / Apply.
struct ToolPanel: View {
    @Bindable var model: EditorModel
    let tool: ToolKind
    let choose: (ToolOption) -> Void
    @AppStorage("interfaceGender") private var gender: InterfaceGender = .female

    var body: some View {
        VStack(spacing: 0) {
            if tool == .adjustments { adjustmentSlider }
            if tool == .retouch, model.selected == .retouch(.heal) { healHint }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(ToolCatalog.options(for: tool, gender: gender)) { option in
                            Button { choose(option) } label: { cell(option) }
                                .buttonStyle(.plain)
                                .id(option)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                }
                .onAppear { proxy.scrollTo(model.selected, anchor: .center) }
            }
            HStack {
                Button("Cancel") { model.close() }
                    .font(.system(size: 17)).foregroundStyle(.black.opacity(0.75))
                    .frame(minWidth: 72, minHeight: 44, alignment: .leading)
                Spacer()
                Button("Apply") { model.apply() }
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(.black)
                    .frame(minWidth: 72, minHeight: 44, alignment: .trailing)
                    .disabled(model.isBusy)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
        .background(Theme.tray.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder private func cell(_ option: ToolOption) -> some View {
        let isSelected = model.selected == option
        VStack(spacing: 5) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let symbol = option.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(isSelected ? Theme.accent : .black.opacity(0.8))
                            .frame(width: 64, height: 64)
                            .background(Color.white.opacity(0.7))
                    } else if let img = thumbnail(for: option) {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 64, height: 64)
                    } else {
                        Rectangle().fill(Color.white.opacity(0.6)).frame(width: 64, height: 64)
                            .overlay(ProgressView().controlSize(.small))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                if option.isAI {
                    Image(systemName: "sparkles").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .padding(4).background(Circle().fill(.black.opacity(0.45))).padding(4)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(isSelected && model.aiJob?.key != option ? .white : .clear, lineWidth: 3))
            .overlay {
                if let job = model.aiJob, job.key == option {
                    TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                        ZStack {
                            RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.9), lineWidth: 3.5)
                            RoundedRectangle(cornerRadius: 16)
                                .trim(from: 0, to: AIJob.fraction(elapsed: ctx.date.timeIntervalSince(job.started)))
                                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        }
                        .padding(-4)
                    }
                    .allowsHitTesting(false)
                }
            }
            .shadow(color: .black.opacity(isSelected ? 0.25 : 0), radius: 4, y: 1)
            Text(option.title)
                .font(.system(size: 11, weight: isSelected ? .bold : .semibold))
                .foregroundStyle(.black)
                .lineLimit(1)
                .frame(width: 72)
        }
        .frame(minWidth: 72, minHeight: 88)
        .contentShape(Rectangle())
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func thumbnail(for option: ToolOption) -> UIImage? {
        if option.isAI {
            if let r = model.aiResults[option] { return EditorModel.faceCrop(r, face: model.analysis.face, side: 150) }
            // Bundled example of the effect; no AI call until the option is tapped.
            if case .ai(let effect, let name) = option,
               let preview = ToolCatalog.previewAssetNames(effect: effect, option: name, gender: gender)
                .lazy.compactMap({ UIImage(named: $0) }).first {
                return preview
            }
            return model.faceThumb
        }
        if option == .original, tool.isAI { return model.faceThumb }
        return model.thumbnails[option]
    }

    private var adjustmentSlider: some View {
        let key = model.activeAdjustKey
        return VStack(spacing: 2) {
            HStack {
                Text(key.rawValue).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(Int((model.adjustments[key] * 100).rounded()))").font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.secondaryText)
            }
            Slider(value: Binding(get: { model.adjustments[key] }, set: { model.setAdjustment($0) }), in: -1...1)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var healHint: some View {
        HStack {
            Image(systemName: "hand.tap").foregroundStyle(Theme.accent)
            Text(model.healSpots.isEmpty ? "Tap blemishes on the photo to heal them" : "\(model.healSpots.count) spot\(model.healSpots.count == 1 ? "" : "s") healed")
                .font(.system(size: 14, weight: .medium))
            Spacer()
            if !model.healSpots.isEmpty {
                Button { model.undoHealSpot() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 36) }
                    .accessibilityLabel("Undo last spot")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}
