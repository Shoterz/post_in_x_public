import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var state
    @State private var scale = UIScale.shared

    var body: some View {
        let _ = scale.factor
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HeaderView()
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.p4) {
                        TopicInputView()
                        if state.captions != nil || state.threadVariants != nil {
                            CaptionListView()
                        }
                    }
                    .padding(.horizontal, Theme.p4)
                    .padding(.vertical, Theme.p4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                StatusView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct HeaderView: View {
    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(Theme.accent)
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(45))
            Text("POST")
                .font(Theme.mono(13, .semibold))
                .tracking(2)
                .foregroundStyle(Theme.text)
            Text("IN")
                .font(Theme.mono(13, .regular))
                .tracking(2)
                .foregroundStyle(Theme.textDim)
            Text("X")
                .font(Theme.mono(13, .semibold))
                .tracking(2)
                .foregroundStyle(Theme.accent)
            Spacer()
            Text(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev")
                .font(Theme.mono(10, .regular))
                .tracking(1)
                .foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, Theme.p4)
        .padding(.vertical, Theme.p3)
        .background(Theme.bg)
        .overlay(Rectangle().fill(Theme.border).frame(height: 1), alignment: .bottom)
    }
}

#Preview {
    ContentView()
        .environment(AppState())
        .frame(width: 800, height: 800)
}
