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

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Brand.Control.radius, style: .continuous)
            let small = size == .small
            configuration.label
                .font(small ? Brand.Control.smallFont : Brand.Control.font)
                .labelStyle(SymbolTitleLabelStyle())
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(
                    .horizontal, small ? Brand.Control.smallPadding : Brand.Control.padding
                )
                .frame(height: small ? Brand.Control.smallHeight : Brand.Control.height)
                .background(fill, in: shape)
                .overlay {
                    if kind == .secondary || kind == .destructive {
                        shape.strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
                    }
                }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Brand.Control.disabledOpacity)
                .pressScale(configuration.isPressed)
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

private struct PressScale: ViewModifier {
    let isPressed: Bool
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? scale : 1)
            .animation(reduceMotion ? nil : Brand.Control.press, value: isPressed)
    }
}

extension View {
    func pressScale(
        _ isPressed: Bool, to scale: CGFloat = Brand.Control.pressedScale
    ) -> some View {
        modifier(PressScale(isPressed: isPressed, scale: scale))
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    var scale = Brand.Control.pressedScale

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressScale(configuration.isPressed, to: scale)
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

        var body: some View {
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
                .pressScale(configuration.isPressed)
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
    static var awaazSmall: AwaazButtonStyle { AwaazButtonStyle(size: .small) }
    static var awaazSmallDestructive: AwaazButtonStyle {
        AwaazButtonStyle(kind: .destructive, size: .small)
    }
}

extension ButtonStyle where Self == AwaazIconButtonStyle {
    static var awaazIcon: AwaazIconButtonStyle { AwaazIconButtonStyle() }
}
