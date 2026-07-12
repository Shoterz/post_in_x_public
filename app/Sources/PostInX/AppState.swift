import Foundation
import Observation

enum PresetType: String, CaseIterable, Identifiable {
    case auto, workflow, tool, book, technews, perspective
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: "Auto"
        case .workflow: "Workflow"
        case .tool: "Tool"
        case .book: "Book"
        case .technews: "Tech news"
        case .perspective: "Perspective"
        }
    }
}

enum OutputMode: String, CaseIterable, Identifiable {
    case single, thread
    var id: String { rawValue }
    var label: String {
        switch self {
        case .single: "Single"
        case .thread: "Thread"
        }
    }
}

enum ModelChoice: String, CaseIterable, Identifiable {
    case smart, fast
    var id: String { rawValue }
    var label: String {
        switch self {
        case .smart: "Smart"
        case .fast: "Fast"
        }
    }
    var subtitle: String {
        switch self {
        case .smart: "Sharper, ~60-120s"
        case .fast: "Faster, ~30-60s"
        }
    }
}

enum AppStatus: Equatable {
    case idle
    case transcribing
    case captionsLoading
    case posting
    case posted(url: String?)
    case error(String)

    var label: String {
        switch self {
        case .idle: "Ready"
        case .transcribing: "Transcribing…"
        case .captionsLoading: "Generating captions…"
        case .posting: "Copying to clipboard…"
        case .posted(let url): url.map { "Copied: \($0)" } ?? "Copied to clipboard."
        case .error(let m): "Error: \(m)"
        }
    }

    var isWorking: Bool {
        switch self {
        case .transcribing, .captionsLoading, .posting: true
        default: false
        }
    }
}

@Observable
final class AppState {
    var brainDump: String = ""
    var type: PresetType = .auto
    var model: ModelChoice = .smart
    var outputMode: OutputMode = .single
    var showAdvancedOptions: Bool = false
    var detectedType: String?
    var remarks: String = ""
    var linksText: String = ""
    var captions: [String]?
    var selectedIndex: Int?
    var editedCaption: String = ""
    var threadVariants: [[String]]?
    var selectedThreadIndex: Int?
    var editedThread: [String] = []
    var mediaPaths: [URL] = []
    var refineFeedback: String = ""
    var status: AppStatus = .idle
    var lastCost: Double?

    var links: [String] {
        let decoded = linksText.removingPercentEncoding ?? linksText
        return decoded
            .split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap { Self.cleanURL($0) }
    }

    private static func cleanURL(_ s: String) -> String? {
        guard let range = s.range(of: #"https?://[^\s,]+"#, options: .regularExpression) else { return nil }
        var url = String(s[range])
        let trimChars = CharacterSet(charactersIn: ".,;:)]}>\"'")
        while let last = url.unicodeScalars.last, trimChars.contains(last) {
            url.removeLast()
        }
        return url.isEmpty ? nil : url
    }

    var canGenerate: Bool {
        guard !status.isWorking else { return false }
        return !brainDump.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canPost: Bool {
        guard !status.isWorking else { return false }
        switch outputMode {
        case .single:
            return selectedIndex != nil &&
                !editedCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .thread:
            return selectedThreadIndex != nil &&
                !editedThread.isEmpty &&
                editedThread.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    var canRefine: Bool {
        guard !status.isWorking else { return false }
        let hasResults = outputMode == .single ? captions != nil : threadVariants != nil
        guard hasResults else { return false }
        return !refineFeedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var mediaAtLimit: Bool {
        let hasVideo = mediaPaths.contains { url in
            let ext = url.pathExtension.lowercased()
            return ["mp4", "mov", "m4v", "avi", "webm"].contains(ext)
        }
        if hasVideo { return true }
        return mediaPaths.count >= 4
    }

    var mediaHint: String? {
        guard !mediaPaths.isEmpty else { return nil }
        let hasVideo = mediaPaths.contains { url in
            let ext = url.pathExtension.lowercased()
            return ["mp4", "mov", "m4v", "avi", "webm"].contains(ext)
        }
        if hasVideo { return "1 video" }
        let hasGif = mediaPaths.contains { url in
            url.pathExtension.lowercased() == "gif"
        }
        if hasGif { return "1 GIF" }
        return "\(mediaPaths.count) image\(mediaPaths.count == 1 ? "" : "s")"
    }

    var threadCharacterIssues: [Int] {
        editedThread.enumerated().compactMap { idx, tweet in
            tweet.count > 280 ? idx : nil
        }
    }

    func clearResults() {
        captions = nil
        threadVariants = nil
        selectedIndex = nil
        selectedThreadIndex = nil
        editedCaption = ""
        editedThread = []
        refineFeedback = ""
        detectedType = nil
        lastCost = nil
    }

    func reset() {
        brainDump = ""
        remarks = ""
        linksText = ""
        mediaPaths = []
        captions = nil
        threadVariants = nil
        detectedType = nil
        selectedIndex = nil
        selectedThreadIndex = nil
        editedCaption = ""
        editedThread = []
        refineFeedback = ""
        status = .idle
        lastCost = nil
    }
}
