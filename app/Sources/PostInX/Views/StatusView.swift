import SwiftUI

struct StatusView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        HStack(spacing: Theme.p2) {
            statusIcon
            Text(state.status.label.uppercased())
                .font(Theme.mono(10, .medium))
                .tracking(1.4)
                .foregroundStyle(statusColor)
            Spacer()
            if let cost = state.lastCost {
                HStack(spacing: 4) {
                    Text("LAST GEN")
                        .font(Theme.mono(9))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textFaint)
                    Text(String(format: "$%.4f", cost))
                        .font(Theme.mono(10, .medium))
                        .foregroundStyle(Theme.textDim)
                }
            }
            if case .posted(let url?) = state.status {
                Link(destination: URL(string: url) ?? URL(string: "https://x.com")!) {
                    Text("OPEN POST →")
                        .font(Theme.mono(10, .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(.horizontal, Theme.p4)
        .padding(.vertical, Theme.p3)
        .background(Theme.bg)
        .overlay(Rectangle().fill(Theme.border).frame(height: 1), alignment: .top)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state.status {
        case .idle:
            Circle().fill(Theme.textFaint).frame(width: 7, height: 7)
        case .transcribing, .captionsLoading, .posting:
            ProgressView().controlSize(.small).tint(Theme.accent)
        case .posted:
            Circle().fill(Theme.success).frame(width: 7, height: 7)
        case .error:
            Circle().fill(Theme.danger).frame(width: 7, height: 7)
        }
    }

    private var statusColor: Color {
        switch state.status {
        case .idle: Theme.textDim
        case .transcribing, .captionsLoading, .posting: Theme.text
        case .posted: Theme.success
        case .error: Theme.danger
        }
    }
}
