import AppKit
import AwaazCore
import SwiftUI

// ADR 0011 D410
struct LineAsk: View {
    @Bindable var line: LineModel
    @FocusState.Binding var isFocused: Bool
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: Brand.Spacing.sm) {
            Mark()
                .frame(width: Brand.Line.askMark, height: Brand.Line.askMark)
                .accessibilityHidden(true)
            TextField("Find", text: $line.query, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .font(Brand.Line.askFont)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
                .focused($isFocused)
                .accessibilityIdentifier("line.ask")
            if line.isAsking {
                Button("Close") { line.query = "" }
                    .buttonStyle(LineCrumbStyle())
                    .accessibilityIdentifier("line.askClose")
            }
        }
        .padding(.leading, Brand.Spacing.md)
        .padding(.trailing, line.isAsking ? Brand.Spacing.xs : Brand.Spacing.md)
        .frame(height: Brand.Line.askHeight)
        .frame(maxWidth: Brand.Line.askWidth)
        .background(Brand.Color.surfaceElevated, in: Capsule(style: .circular))
        .overlay {
            Capsule(style: .circular).strokeBorder(
                Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
        }
        .shadow(
            color: .black.opacity(Brand.Line.askShadowOpacity), radius: Brand.Line.askShadowRadius,
            y: Brand.Line.askShadowOffset
        )
        .contentShape(Capsule(style: .circular))
        .onTapGesture { isFocused = true }
        // ADR 0011 D417
        .onChange(of: line.query.isEmpty) { _, isEmpty in
            if isEmpty { Task { Self.forgetTyping() } }
        }
    }

    // ADR 0011 D417
    private static func forgetTyping() {
        guard let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isFieldEditor,
            let text = field.textStorage
        else { return }
        field.undoManager?.removeAllActions(withTarget: text)
    }

    private var prompt: String {
        let key = appState.settings.hotkey.keyName
        return appState.settings.tapsToToggle
            ? "Tap \(key) to find anything you said or heard"
            : "Hold \(key) to find anything you said or heard"
    }
}
