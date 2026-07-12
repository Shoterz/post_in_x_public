import SwiftUI

enum Theme {
    // Backgrounds (darkest → lightest layer)
    static let bg = Color(red: 0.04, green: 0.04, blue: 0.05)              // #0A0A0C base
    static let surface = Color(red: 0.07, green: 0.07, blue: 0.09)         // #131318 cards
    static let surfaceHi = Color(red: 0.10, green: 0.10, blue: 0.14)       // #1A1A22 elevated
    static let surfaceHover = Color(red: 0.13, green: 0.13, blue: 0.17)    // #21212B hover

    // Borders / dividers
    static let border = Color(red: 0.16, green: 0.16, blue: 0.21)          // #2A2A35
    static let borderStrong = Color(red: 0.22, green: 0.22, blue: 0.28)    // #383848

    // Text
    static let text = Color(red: 0.91, green: 0.91, blue: 0.93)            // #E8E8EC primary
    static let textDim = Color(red: 0.63, green: 0.63, blue: 0.66)         // #A0A0A8 secondary
    static let textFaint = Color(red: 0.42, green: 0.42, blue: 0.46)       // #6B6B75 captions

    // Accent — deep green (white-text safe)
    static let accent = Color(red: 0.11, green: 0.55, blue: 0.32)          // #1C8C52
    static let accentDim = Color(red: 0.08, green: 0.42, blue: 0.24)       // #156B3E
    static let accentSoft = Color(red: 0.11, green: 0.55, blue: 0.32, opacity: 0.12)

    // Status colors
    static let success = Color(red: 0.42, green: 0.85, blue: 0.55)         // #6BD98C
    static let warning = Color(red: 1.0, green: 0.78, blue: 0.30)          // #FFC74D
    static let danger  = Color(red: 1.0, green: 0.38, blue: 0.41)          // #FF6068

    // Shape language (radii don't scale — they're shape language not size)
    static let radius: CGFloat = 10
    static let radiusSm: CGFloat = 6
    static let radiusLg: CGFloat = 14

    // Spacing — scale with UIScale so layout breathes proportionally
    static var p1: CGFloat { 6  * UIScale.shared.factor }
    static var p2: CGFloat { 10 * UIScale.shared.factor }
    static var p3: CGFloat { 16 * UIScale.shared.factor }
    static var p4: CGFloat { 24 * UIScale.shared.factor }
    static var p5: CGFloat { 32 * UIScale.shared.factor }

    /// Scale a raw size value (frame heights, image dimensions, etc) by the current UI scale.
    static func size(_ value: CGFloat) -> CGFloat { value * UIScale.shared.factor }

    // Fonts — multiply requested point size by UI scale factor
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * UIScale.shared.factor, weight: weight, design: .monospaced)
    }
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * UIScale.shared.factor, weight: weight, design: .default)
    }
}

struct ThemedCard<Content: View>: View {
    let content: Content
    var padding: CGFloat = Theme.p3
    var elevated: Bool = false

    init(elevated: Bool = false, padding: CGFloat = Theme.p3, @ViewBuilder content: () -> Content) {
        self.elevated = elevated
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(elevated ? Theme.surfaceHi : Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
            )
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: AnyView? = nil

    init(_ title: String, @ViewBuilder trailing: () -> some View) {
        self.title = title
        self.trailing = AnyView(trailing())
    }

    init(_ title: String) {
        self.title = title
        self.trailing = nil
    }

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(Theme.mono(11, .medium))
                .tracking(1.2)
                .foregroundStyle(Theme.textDim)
            Spacer()
            trailing
        }
    }
}

struct ThemedButtonStyle: ButtonStyle {
    var variant: Variant = .secondary
    enum Variant { case primary, secondary, ghost, danger }

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color
        let bg: Color
        let border: Color
        switch variant {
        case .primary:
            fg = .white; bg = Theme.accent; border = Theme.accent
        case .secondary:
            fg = Theme.text; bg = Theme.surfaceHi; border = Theme.border
        case .ghost:
            fg = Theme.text; bg = .clear; border = .clear
        case .danger:
            fg = Theme.danger; bg = Theme.surfaceHi; border = Theme.border
        }
        return configuration.label
            .font(Theme.ui(13, .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(fg)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm, style: .continuous)
                    .fill(configuration.isPressed ? bg.opacity(0.7) : bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusSm, style: .continuous)
                            .strokeBorder(border, lineWidth: 1)
                    )
            )
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

extension ButtonStyle where Self == ThemedButtonStyle {
    static var primary: ThemedButtonStyle { ThemedButtonStyle(variant: .primary) }
    static var secondary: ThemedButtonStyle { ThemedButtonStyle(variant: .secondary) }
    static var ghost: ThemedButtonStyle { ThemedButtonStyle(variant: .ghost) }
    static var danger: ThemedButtonStyle { ThemedButtonStyle(variant: .danger) }
}

struct ModelPickerButton: View {
    @Binding var selection: ModelChoice

    var body: some View {
        Menu {
            ForEach(ModelChoice.allCases) { choice in
                Button {
                    selection = choice
                } label: {
                    VStack(alignment: .leading) {
                        Text(choice.label)
                        Text(choice.subtitle)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(selection == .smart ? Theme.accent : Theme.success)
                    .frame(width: 7, height: 7)
                Text(selection.label)
                    .font(Theme.ui(12, .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .foregroundStyle(Theme.text)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(Theme.surfaceHi)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusSm)
                            .strokeBorder(Theme.border)
                    )
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct TypePickerSegmented: View {
    @Binding var selection: PresetType

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PresetType.allCases) { type in
                let active = selection == type
                Button {
                    selection = type
                } label: {
                    Text(type.label)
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
}
