import SwiftUI
import UniformTypeIdentifiers

struct MediaDropZone: View {
    @Environment(AppState.self) private var state
    @State private var isTargeted = false
    @State private var showFilePicker = false

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "webm"]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "bmp"]
    private static let allowedTypes: [UTType] = [.image, .gif, .movie, .mpeg4Movie, .quickTimeMovie]

    private var hasVideo: Bool {
        state.mediaPaths.contains { Self.videoExtensions.contains($0.pathExtension.lowercased()) }
    }

    private var countLabel: String {
        if hasVideo { return "1 video" }
        let hasGif = state.mediaPaths.contains { $0.pathExtension.lowercased() == "gif" }
        if hasGif { return "1 GIF" }
        return "\(state.mediaPaths.count)/4 images"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.p2) {
            if state.mediaPaths.isEmpty {
                dropTarget
            } else {
                thumbnailStrip
            }
        }
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: Self.allowedTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                addMedia(urls)
            }
        }
    }

    @ViewBuilder
    private var dropTarget: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 14))
                .foregroundStyle(isTargeted ? Theme.accent : Theme.textFaint)
            Text("Drop images or video, or")
                .font(Theme.ui(12))
                .foregroundStyle(Theme.textFaint)
            Button { showFilePicker = true } label: {
                Text("browse")
                    .font(Theme.ui(12, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, minHeight: Theme.size(44))
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(isTargeted ? Theme.accentSoft : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(
                            isTargeted ? Theme.accent : Theme.border,
                            style: StrokeStyle(lineWidth: 1, dash: [6, 4])
                        )
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
    }

    @ViewBuilder
    private var thumbnailStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Media")
                    .font(Theme.mono(10, .medium))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textDim)
                Spacer()
                Text(countLabel)
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textFaint)
            }
            HStack(spacing: 8) {
                ForEach(Array(state.mediaPaths.enumerated()), id: \.offset) { idx, url in
                    ZStack(alignment: .topTrailing) {
                        mediaThumbnail(url)
                        Button {
                            state.mediaPaths.remove(at: idx)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 4, y: -4)
                    }
                }
                if !state.mediaAtLimit {
                    Button { showFilePicker = true } label: {
                        RoundedRectangle(cornerRadius: Theme.radiusSm)
                            .strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(width: Theme.size(56), height: Theme.size(56))
                            .overlay(
                                Image(systemName: "plus")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Theme.textFaint)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                handleDrop(providers)
            }
        }
    }

    @ViewBuilder
    private func mediaThumbnail(_ url: URL) -> some View {
        let ext = url.pathExtension.lowercased()
        let isVideo = Self.videoExtensions.contains(ext)

        ZStack {
            if let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Theme.size(56), height: Theme.size(56))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSm))
            } else {
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(Theme.surfaceHi)
                    .frame(width: Theme.size(56), height: Theme.size(56))
                    .overlay(
                        Image(systemName: isVideo ? "video" : "photo")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textFaint)
                    )
            }
            if isVideo {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 2)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusSm)
                .strokeBorder(Theme.border)
        )
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    addMedia([url])
                }
            }
        }
        return true
    }

    private func addMedia(_ urls: [URL]) {
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let isVideo = Self.videoExtensions.contains(ext)
            let isImage = Self.imageExtensions.contains(ext)
            guard isVideo || isImage else { continue }
            guard !state.mediaPaths.contains(url) else { continue }

            if isVideo {
                state.mediaPaths = [url]
                return
            }

            if hasVideo {
                state.mediaPaths = [url]
                continue
            }

            if state.mediaPaths.count >= 4 { break }
            state.mediaPaths.append(url)
        }
    }
}
