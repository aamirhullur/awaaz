import SwiftUI

/// The segmented control, the mock's .seg: the options on a deep well, the chosen one lifted on
/// the control fill. A choice changes at once, with no slide, since it is made often. Each
/// option is a button VoiceOver reads with its selected state, inside a group labelled `title`;
/// the arrow keys move the choice while the control has focus.
struct AwaazSegmented<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: Brand.Segmented.inset) {
            ForEach(options, id: \.self) { option in
                segment(option)
            }
        }
        .padding(Brand.Segmented.inset)
        .background(
            Brand.Color.wellDeep,
            in: RoundedRectangle(cornerRadius: Brand.Segmented.radius, style: .continuous)
        )
        .fixedSize()
        .focusable()
        .onMoveCommand { direction in
            move(direction)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func segment(_ option: Value) -> some View {
        let isOn = option == selection
        let shape = RoundedRectangle(
            cornerRadius: Brand.Segmented.segmentRadius, style: .continuous)
        return Button {
            selection = option
        } label: {
            Text(label(option))
                .font(Brand.Segmented.font.weight(isOn ? .medium : .regular))
                .foregroundStyle(isOn ? Brand.Color.textPrimary : Brand.Color.textSecondary)
                .padding(.horizontal, Brand.Segmented.padding)
                .frame(height: Brand.Segmented.height)
                .background {
                    if isOn {
                        shape
                            .fill(Brand.Color.control)
                            .shadow(
                                color: .black.opacity(Brand.Segmented.shadowOpacity),
                                radius: Brand.Segmented.shadowRadius,
                                y: Brand.Segmented.shadowOffset
                            )
                            .overlay {
                                shape.strokeBorder(
                                    Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth / 2)
                            }
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func move(_ direction: MoveCommandDirection) {
        guard let index = options.firstIndex(of: selection) else { return }
        switch direction {
        case .left where index > 0:
            selection = options[index - 1]
        case .right where index < options.count - 1:
            selection = options[index + 1]
        default:
            break
        }
    }
}
