import SwiftUI

struct TopicInputView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        ThemedCard {
            VStack(alignment: .leading, spacing: Theme.p3) {
                SectionHeader("Brain dump")

                ZStack(alignment: .topLeading) {
                    if state.brainDump.isEmpty {
                        Text("Dump everything on your mind — anecdotes, experiences, half-formed thoughts. The AI will distill it into a polished post.")
                            .font(Theme.ui(13))
                            .foregroundStyle(Theme.textFaint)
                            .padding(Theme.p2)
                            .padding(.top, 1)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $s.brainDump)
                        .font(Theme.ui(13))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.size(160), maxHeight: Theme.size(400))
                        .scrollContentBackground(.hidden)
                        .padding(Theme.p2)
                }
                .background(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .fill(Theme.surfaceHi)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.radiusSm)
                                .strokeBorder(Theme.border)
                        )
                )

                MediaDropZone()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Type")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    TypePickerSegmented(selection: $s.type)
                    if state.type == .auto {
                        if let detected = state.detectedType {
                            Text("Auto detected → \(detected)")
                                .font(Theme.mono(10))
                                .foregroundStyle(Theme.accent)
                        } else {
                            Text("Auto: AI reads your input and picks the preset")
                                .font(Theme.mono(10))
                                .foregroundStyle(Theme.textFaint)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Format")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    HStack(spacing: 4) {
                        ForEach(OutputMode.allCases) { mode in
                            let active = s.outputMode == mode
                            Button {
                                s.outputMode = mode
                                state.clearResults()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: mode == .single ? "text.bubble" : "text.line.first.and.arrowtriangle.forward")
                                        .font(.system(size: 10))
                                    Text(mode.label)
                                }
                                .font(Theme.ui(12, active ? .semibold : .regular))
                                .foregroundStyle(active ? .white : Theme.textDim)
                                .frame(maxWidth: .infinity, minHeight: Theme.size(28))
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                                        .fill(active ? Theme.accent : Color.clear)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: Theme.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.radius)
                            .fill(Theme.surfaceHi)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.radius)
                                    .strokeBorder(Theme.border, lineWidth: 1)
                            )
                    )
                }

                advancedOptions

                HStack(spacing: Theme.p2) {
                    Spacer()
                    ModelPickerButton(selection: $s.model)
                    Button {
                        Task { await generate() }
                    } label: {
                        HStack(spacing: 6) {
                            if state.status == .captionsLoading {
                                ProgressView().controlSize(.small).tint(.white)
                            }
                            Text(state.captions == nil && state.threadVariants == nil
                                ? (state.outputMode == .thread ? "Generate thread →" : "Generate posts →")
                                : "Regenerate →")
                        }
                    }
                    .buttonStyle(.primary)
                    .disabled(!state.canGenerate)
                }
            }
        }
    }

    @ViewBuilder
    private var advancedOptions: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: Theme.p3) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    state.showAdvancedOptions.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(state.showAdvancedOptions ? 90 : 0))
                    Text("More options")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                }
                .foregroundStyle(Theme.textDim)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state.showAdvancedOptions {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Remarks · optional")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    themedTextField(
                        text: $s.remarks,
                        placeholder: "e.g. punchier than usual, lean into the frustration"
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Links · optional, space or comma separated")
                        .font(Theme.mono(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textDim)
                    themedTextField(
                        text: $s.linksText,
                        placeholder: "https://… https://…"
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func themedTextField(text: Binding<String>, placeholder: String) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Theme.textFaint))
            .textFieldStyle(.plain)
            .font(Theme.ui(13))
            .foregroundStyle(Theme.text)
            .padding(Theme.p2)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(Theme.surfaceHi)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusSm)
                            .strokeBorder(Theme.border)
                    )
            )
    }

    @MainActor
    private func generate() async {
        state.status = .captionsLoading
        do {
            if state.outputMode == .thread {
                let result = try await PythonRunner.shared.generateThreads(
                    type: state.type,
                    brainDump: state.brainDump,
                    links: state.links,
                    remarks: state.remarks,
                    model: state.model,
                    mediaHint: state.mediaHint
                )
                state.threadVariants = result.threads
                state.captions = nil
                state.detectedType = result.detectedType
                state.lastCost = result.costUSD
                state.selectedThreadIndex = nil
                state.editedThread = []
            } else {
                let result = try await PythonRunner.shared.generateCaptions(
                    type: state.type,
                    brainDump: state.brainDump,
                    links: state.links,
                    remarks: state.remarks,
                    model: state.model,
                    mediaHint: state.mediaHint
                )
                state.captions = result.captions
                state.threadVariants = nil
                state.detectedType = result.detectedType
                state.lastCost = result.costUSD
                state.selectedIndex = nil
                state.editedCaption = ""
            }
            state.status = .idle
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}
