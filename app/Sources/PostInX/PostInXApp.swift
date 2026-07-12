import SwiftUI

@main
struct PostInXApp: App {
    @State private var state = AppState()

    var body: some Scene {
        WindowGroup("PostInX") {
            ContentView()
                .environment(state)
                .frame(minWidth: 720, idealWidth: 880, minHeight: 720, idealHeight: 900)
                .preferredColorScheme(.dark)
                .background(Theme.bg)
                .tint(Theme.accent)
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            TextEditingCommands()
            CommandGroup(after: .appInfo) {
                Button("Zoom In") { UIScale.shared.zoomIn() }
                    .keyboardShortcut("=", modifiers: .command)
                Button("Zoom Out") { UIScale.shared.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Reset Zoom") { UIScale.shared.reset() }
                    .keyboardShortcut("0", modifiers: .command)
            }
        }
    }
}

@Observable
final class UIScale {
    static let shared = UIScale()
    var factor: CGFloat = 1.0
    private init() {}

    func zoomIn()  { factor = min(factor + 0.1, 1.6) }
    func zoomOut() { factor = max(factor - 0.1, 0.8) }
    func reset()   { factor = 1.0 }
}
