import SwiftUI

// ADR 0011 D97
struct AwaazButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case destructive
        case destructiveProminent
    }

    enum Size {
        case regular
        case small
    }

    var kind: Kind = .secondary
    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration, kind: kind, size: size)
    }

    private struct Styled: View {
        let configuration: Configuration
        let kind: Kind
        let size: Size
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let _ = BenchCount.hit("Styled")
            let shape = RoundedRectangle(
                cornerRadius: Brand.Control.radius, style: .continuous)
            configuration.label
                .font(size == .regular ? Brand.Control.font : Brand.Control.smallFont)
                .labelStyle(SymbolTitleLabelStyle())
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(
                    .horizontal,
                    size == .regular ? Brand.Control.padding : Brand.Control.smallPadding
                )
                .frame(
                    height: size == .regular ? Brand.Control.height : Brand.Control.smallHeight
                )
                .background(fill, in: shape)
                .overlay {
                    if hasHairline {
                        shape.strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
                    }
                }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Brand.Control.disabledOpacity)
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
        }

        private var hasHairline: Bool {
            kind == .secondary || kind == .destructive
        }

        private var fill: Color {
            switch kind {
            case .primary: .accentColor
            case .destructiveProminent: Brand.Color.danger
            case .secondary, .destructive:
                configuration.isPressed ? Brand.Color.wellDeep : Brand.Color.control
            }
        }

        private var foreground: Color {
            switch kind {
            case .primary: .white
            case .destructiveProminent: Brand.Color.onAccent
            case .secondary: Brand.Color.textPrimary
            case .destructive: Brand.Color.danger
            }
        }
    }
}

// ADR 0011 D98
private struct SymbolTitleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Brand.Control.symbolGap) {
            configuration.icon
                .imageScale(.small)
            configuration.title
        }
    }
}

// ADR 0011 D99
struct AwaazIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let _ = BenchCount.hit("Styled")
            let shape = RoundedRectangle(cornerRadius: Brand.Control.radius, style: .continuous)
            configuration.label
                .labelStyle(.iconOnly)
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(width: Brand.Control.iconSize, height: Brand.Control.iconSize)
                .background(
                    configuration.isPressed
                        ? Brand.Color.selection : isHovered ? Brand.Color.hover : .clear,
                    in: shape
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Brand.Control.disabledOpacity)
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == AwaazButtonStyle {
    // ADR 0011 D100
    static var awaaz: AwaazButtonStyle { AwaazButtonStyle() }
    // ADR 0011 D101
    static var awaazPrimary: AwaazButtonStyle { AwaazButtonStyle(kind: .primary) }
    // ADR 0011 D102
    static var awaazDestructive: AwaazButtonStyle { AwaazButtonStyle(kind: .destructive) }
    // ADR 0011 D103
    static var awaazDestructiveProminent: AwaazButtonStyle {
        AwaazButtonStyle(kind: .destructiveProminent)
    }
    static var awaazSmall: AwaazButtonStyle { AwaazButtonStyle(size: .small) }
    static var awaazSmallDestructive: AwaazButtonStyle {
        AwaazButtonStyle(kind: .destructive, size: .small)
    }
}

extension ButtonStyle where Self == AwaazIconButtonStyle {
    static var awaazIcon: AwaazIconButtonStyle { AwaazIconButtonStyle() }
}
