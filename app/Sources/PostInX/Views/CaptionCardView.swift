import SwiftUI
import AppKit

struct CaptionListView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ThemedCard {
            VStack(alignment: .leading, spacing: Theme.p3) {
                SectionHeader(state.outputMode == .thread ? "Thread options" : "Caption options") {
                    if let cost = state.lastCost {
                        Text(String(format: "$%.4f", cost))
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.textFaint)
                    }
                }

                if state.outputMode == .thread {
                    if let threads = state.threadVariants {
                        VStack(spacing: Theme.p3) {
                            ForEach(Array(threads.enumerated()), id: \.offset) { idx, tweets in
                                ThreadVariantCardView(index: idx, tweets: tweets)
                            }
                        }
                    }
                } else {
                    if let captions = state.captions {
                        VStack(spacing: Theme.p2) {
                            ForEach(Array(captions.enumerated()), id: \.offset) { idx, text in
                                CaptionCardView(index: idx, text: text)
                            }
                        }
                    }
                }

                RefineView()

                if state.outputMode == .single && state.selectedIndex != nil {
                    Divider().background(Theme.border)
                    EditAndPostView()
                }
                if state.outputMode == .thread && state.selectedThreadIndex != nil {
                    Divider().background(Theme.border)
                    ThreadEditAndPostView()
                }
            }
        }
    }
}

struct CaptionCardView: View {
    @Environment(AppState.self) private var state
    @State private var isHovering = false
    let index: Int
    let text: String

    private var isSelected: Bool { state.selectedIndex == index }
    private var angleLabel: String {
        switch index {
        case 0: "One-liner"
        case 1: "Setup → payoff"
        case 2: "Full take"
        default: "Option \(index + 1)"
        }
    }

    private var fillColor: Color {
        if isSelected { return Theme.accentSoft }
        if isHovering { return Theme.surfaceHover }
        return Theme.surfaceHi
    }

    private var strokeColor: Color {
        if isSelected { return Theme.accent }
        if isHovering { return Theme.borderStrong }
        return Theme.border
    }

    var body: some View {
        let headerColor: Color = isSelected ? Theme.accent : Theme.textFaint
        let strokeWidth: CGFloat = isSelected ? 1.5 : 1
        let scale: CGFloat = (isHovering && !isSelected) ? 1.005 : 1.0

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("0\(index + 1) · \(angleLabel)".uppercased())
                    .font(Theme.mono(10, .medium))
                    .tracking(1.2)
                    .foregroundStyle(headerColor)
                Spacer()
                Text("\(text.count) chars")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
            }
            Text(text)
                .font(Theme.ui(14))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.p3)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                )
        )
        .scaleEffect(scale)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            state.selectedIndex = index
            state.editedCaption = text
        }
    }
}

struct RefineView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: Theme.p2) {
            Divider().background(Theme.border)
            SectionHeader("Refine")
            HStack(spacing: Theme.p2) {
                TextField(
                    "",
                    text: $s.refineFeedback,
                    prompt: Text("e.g. cut option 3 shorter, use \"a pair leaves\" phrasing")
                        .foregroundStyle(Theme.textFaint)
                )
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
                Button {
                    Task { await refine() }
                } label: {
                    HStack(spacing: 6) {
                        if state.status == .captionsLoading {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text("Refine →")
                    }
                }
                .buttonStyle(.primary)
                .disabled(!state.canRefine)
            }
        }
    }

    @MainActor
    private func refine() async {
        let feedback = state.refineFeedback
        state.status = .captionsLoading
        do {
            if state.outputMode == .thread {
                let previousThreads = state.threadVariants
                let result = try await PythonRunner.shared.generateThreads(
                    type: state.type,
                    brainDump: state.brainDump,
                    links: state.links,
                    remarks: feedback,
                    model: state.model,
                    previous: previousThreads
                )
                state.threadVariants = result.threads
                state.detectedType = result.detectedType
                state.lastCost = result.costUSD
                state.selectedThreadIndex = nil
                state.editedThread = []
            } else {
                let previousCaptions = state.captions
                let result = try await PythonRunner.shared.generateCaptions(
                    type: state.type,
                    brainDump: state.brainDump,
                    links: state.links,
                    remarks: feedback,
                    model: state.model,
                    previous: previousCaptions
                )
                state.captions = result.captions
                state.detectedType = result.detectedType
                state.lastCost = result.costUSD
                state.selectedIndex = nil
                state.editedCaption = ""
            }
            state.refineFeedback = ""
            state.status = .idle
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}

struct EditAndPostView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: Theme.p2) {
            SectionHeader("Edit before posting")
            TextEditor(text: $s.editedCaption)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.text)
                .frame(minHeight: Theme.size(100), maxHeight: Theme.size(200))
                .scrollContentBackground(.hidden)
                .padding(Theme.p2)
                .background(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .fill(Theme.surfaceHi)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.radiusSm)
                                .strokeBorder(Theme.border)
                        )
                )
            HStack {
                Text("\(state.editedCaption.count) chars")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
                Spacer()
                Button {
                    copyToClipboard()
                } label: {
                    Text("Copy")
                }
                .buttonStyle(.secondary)
                .disabled(!state.canPost)
                Button {
                    Task { await dryRun() }
                } label: {
                    Text("Dry run")
                }
                .buttonStyle(.secondary)
                .disabled(!state.canPost)
                Button {
                    Task { await postToX() }
                } label: {
                    HStack(spacing: 6) {
                        if state.status == .posting {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text("Post to X →")
                    }
                }
                .buttonStyle(.primary)
                .disabled(!state.canPost)
            }
        }
    }

    @MainActor
    private func copyToClipboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(state.editedCaption, forType: .string)
        state.status = .posted(url: nil)
    }

    @MainActor
    private func dryRun() async {
        state.status = .posting
        do {
            let result = try await PythonRunner.shared.postCaption(state.editedCaption, dryRun: true, mediaPaths: state.mediaPaths)
            if result.readyToPost == true {
                state.status = .posted(url: nil)
            } else {
                state.status = .error("Dry run: post button not ready")
            }
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }

    @MainActor
    private func postToX() async {
        state.status = .posting
        do {
            let result = try await PythonRunner.shared.postCaption(state.editedCaption, mediaPaths: state.mediaPaths)
            state.status = .posted(url: result.statusURL)
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}

struct ThreadVariantCardView: View {
    @Environment(AppState.self) private var state
    @State private var isHovering = false
    let index: Int
    let tweets: [String]

    private var isSelected: Bool { state.selectedThreadIndex == index }

    private var variantLabel: String {
        switch index {
        case 0: "Narrative arc"
        case 1: "Listicle thread"
        case 2: "Deep dive"
        default: "Variant \(index + 1)"
        }
    }

    private var fillColor: Color {
        if isSelected { return Theme.accentSoft }
        if isHovering { return Theme.surfaceHover }
        return Theme.surfaceHi
    }

    private var strokeColor: Color {
        if isSelected { return Theme.accent }
        if isHovering { return Theme.borderStrong }
        return Theme.border
    }

    var body: some View {
        let headerColor: Color = isSelected ? Theme.accent : Theme.textFaint
        let strokeWidth: CGFloat = isSelected ? 1.5 : 1
        let scale: CGFloat = (isHovering && !isSelected) ? 1.005 : 1.0

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("0\(index + 1) · \(variantLabel)".uppercased())
                    .font(Theme.mono(10, .medium))
                    .tracking(1.2)
                    .foregroundStyle(headerColor)
                Spacer()
                Text("\(tweets.count) tweets")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(tweets.enumerated()), id: \.offset) { tweetIdx, tweet in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(spacing: 0) {
                            Text("\(tweetIdx + 1)")
                                .font(Theme.mono(9, .medium))
                                .foregroundStyle(Theme.textDim)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(Theme.surface))
                                .overlay(Circle().strokeBorder(Theme.border))
                            if tweetIdx < tweets.count - 1 {
                                Rectangle()
                                    .fill(Theme.border)
                                    .frame(width: 1)
                                    .frame(maxHeight: .infinity)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(tweet)
                                .font(Theme.ui(13))
                                .foregroundStyle(Theme.text)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(tweet.count)/280")
                                .font(Theme.mono(9))
                                .foregroundStyle(tweet.count > 280 ? Theme.danger : Theme.textFaint)
                        }
                        .padding(.bottom, tweetIdx < tweets.count - 1 ? 8 : 0)
                    }
                }
            }
        }
        .padding(Theme.p3)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                )
        )
        .scaleEffect(scale)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            state.selectedThreadIndex = index
            state.editedThread = tweets
        }
    }
}

struct ThreadEditAndPostView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: Theme.p2) {
            SectionHeader("Edit thread before posting") {
                let total = state.editedThread.reduce(0) { $0 + $1.count }
                Text("\(state.editedThread.count) tweets · \(total) total chars")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
            }

            ForEach(Array(state.editedThread.indices), id: \.self) { idx in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Tweet \(idx + 1)/\(state.editedThread.count)")
                            .font(Theme.mono(10, .medium))
                            .foregroundStyle(Theme.textDim)
                        Spacer()
                        let count = state.editedThread[idx].count
                        Text("\(count)/280")
                            .font(Theme.mono(10))
                            .foregroundStyle(count > 280 ? Theme.danger : Theme.textFaint)
                    }
                    TextEditor(text: $s.editedThread[idx])
                        .font(Theme.ui(13))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.size(60), maxHeight: Theme.size(120))
                        .scrollContentBackground(.hidden)
                        .padding(Theme.p2)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.radiusSm)
                                .fill(Theme.surfaceHi)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                                        .strokeBorder(
                                            state.editedThread[idx].count > 280
                                                ? Theme.danger
                                                : Theme.border
                                        )
                                )
                        )
                }
            }

            HStack {
                if !state.threadCharacterIssues.isEmpty {
                    Text("Tweets \(state.threadCharacterIssues.map { String($0 + 1) }.joined(separator: ", ")) over 280 chars")
                        .font(Theme.mono(10))
                        .foregroundStyle(Theme.danger)
                }
                Spacer()
                Button { copyThread() } label: { Text("Copy") }
                    .buttonStyle(.secondary)
                    .disabled(!state.canPost)
                Button {
                    Task { await dryRunThread() }
                } label: {
                    Text("Dry run")
                }
                .buttonStyle(.secondary)
                .disabled(!state.canPost || !state.threadCharacterIssues.isEmpty)
                Button {
                    Task { await postThreadToX() }
                } label: {
                    HStack(spacing: 6) {
                        if state.status == .posting {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text("Post thread to X →")
                    }
                }
                .buttonStyle(.primary)
                .disabled(!state.canPost || !state.threadCharacterIssues.isEmpty)
            }
        }
    }

    @MainActor
    private func copyThread() {
        let formatted = state.editedThread.enumerated().map { idx, tweet in
            "[\(idx + 1)/\(state.editedThread.count)]\n\(tweet)"
        }.joined(separator: "\n\n---\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formatted, forType: .string)
        state.status = .posted(url: nil)
    }

    @MainActor
    private func dryRunThread() async {
        state.status = .posting
        do {
            let result = try await PythonRunner.shared.postThread(
                state.editedThread,
                dryRun: true,
                mediaPaths: state.mediaPaths
            )
            if result.readyToPost == true {
                state.status = .posted(url: nil)
            } else {
                state.status = .error("Dry run: post button not ready")
            }
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }

    @MainActor
    private func postThreadToX() async {
        state.status = .posting
        do {
            let result = try await PythonRunner.shared.postThread(
                state.editedThread,
                mediaPaths: state.mediaPaths
            )
            state.status = .posted(url: result.statusURL)
        } catch {
            state.status = .error(error.localizedDescription)
        }
    }
}
