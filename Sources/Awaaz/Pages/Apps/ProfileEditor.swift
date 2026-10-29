import AwaazCore
import SwiftUI

/// The selected profile on the Apps page: how much awaaz edits there as a three stop slider over
/// a sample take that shows what the level does, then the tone, lists, the extra instruction,
/// and the apps the profile covers. Every change is saved at once.
struct ProfileEditor: View {
    let profile: AppProfile
    /// Saves the changed profile at once.
    let save: (AppProfile) -> Void
    /// Asks to delete the profile; nil for the built-in ones, which stay.
    let delete: (() -> Void)?
    /// The take the slider's sample shows; the fixed one until a real take can stand in.
    var sample: LevelSample = .fixed
    @State private var showsChanges = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("How much awaaz edits in \(profile.destination)")
            LevelSlider(level: binding(\.rewriteLevel))
            LevelSampleCard(
                changes: sample.changes(at: profile.rewriteLevel),
                destination: profile.destination, showsChanges: $showsChanges
            )
            .padding(.top, Brand.Spacing.lg)
            .padding(.bottom, Brand.Spacing.xl - Brand.Spacing.xs)
            row("Tone", detail: profile.tone.detail) {
                // A popup where the four segments do not fit, so a narrow window never
                // pushes the editor past its edge.
                ViewThatFits(in: .horizontal) {
                    AwaazSegmented(
                        title: "Tone", options: AppProfile.Tone.allCases,
                        selection: binding(\.tone), label: \.title)
                    Picker("Tone", selection: binding(\.tone)) {
                        ForEach(AppProfile.Tone.allCases, id: \.self) { tone in
                            Text(tone.title).tag(tone)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .accessibilityIdentifier("apps.profile.tone")
            }
            row(
                "Lists when you count things out",
                detail: "Off, and a take stays one paragraph, as a prompt to an agent should."
            ) {
                Toggle("Lists when you count things out", isOn: binding(\.allowsLists))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityIdentifier("apps.profile.lists")
            }
            instructionRow
            if delete != nil {
                row("Name", detail: "How this profile reads in the list and on a take.") {
                    TextField("Name", text: binding(\.name))
                        .labelsHidden()
                        .awaazField()
                        .frame(maxWidth: Brand.Window.tableHistoryLeadingColumnWidth * 3 / 2)
                        .accessibilityIdentifier("apps.profile.name")
                }
            }
            apps
            if let delete {
                Button("Delete Profile...", systemImage: Brand.Symbol.delete, role: .destructive) {
                    delete()
                }
                .buttonStyle(.awaazDestructive)
                .padding(.top, Brand.Spacing.xl)
                .accessibilityIdentifier("apps.profile.delete")
            }
        }
    }

    /// A small capitals heading over a part of the page, as the mockup's labels are.
    private func label(_ text: String) -> some View {
        Text(text)
            .font(Brand.Font.panelCaption.weight(.semibold))
            .tracking(Brand.Font.Tracking.panelCaption)
            .textCase(.uppercase)
            .foregroundStyle(Brand.Color.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }

    /// One setting under a hairline: its name and a line on what it does, the control trailing.
    private func row(
        _ title: String, detail: String, @ViewBuilder control: () -> some View
    ) -> some View {
        VStack(spacing: 0) {
            Divider()
            // Side by side while the title keeps a readable width; the control goes under it
            // otherwise, instead of squeezing the title a few letters to a line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Brand.Spacing.lg) {
                    titled(title, detail: detail)
                        .frame(minWidth: Brand.Window.profileRowTitleMinWidth, alignment: .leading)
                    Spacer(minLength: Brand.Spacing.sm)
                    control()
                }
                VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
                    titled(title, detail: detail)
                    control()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Brand.Spacing.md)
        }
    }

    private func titled(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xxs / 2) {
            Text(title)
                .font(Brand.Font.settingsEmphasis)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(detail)
                .font(Brand.Font.historyMeta)
                .foregroundStyle(Brand.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The extra instruction, as wide as the column under its title.
    private var instructionRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
                titled(
                    "Extra instruction",
                    detail: "Anything the writer should know about \(profile.destination).")
                TextField(
                    "Extra instruction", text: instruction,
                    prompt: Text("Code names stay as I spell them."), axis: .vertical
                )
                .labelsHidden()
                .lineLimit(
                    Brand.Window.instructionMinimumLines...Brand.Window.instructionMaximumLines
                )
                .awaazField(multiline: true)
                .accessibilityIdentifier("apps.profile.instruction")
            }
            .padding(.vertical, Brand.Spacing.md)
        }
    }

    /// The apps the profile covers, or what the Default covers.
    private var apps: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                label("Apps")
                if profile.id != AppProfile.default.id {
                    Text(profile.bundleIDs.count, format: .number)
                        .font(Brand.Font.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                }
            }
            if profile.id == AppProfile.default.id {
                Text("Every app without a profile of its own.")
                    .font(Brand.Font.settingsBody)
                    .foregroundStyle(Brand.Color.textSecondary)
            } else {
                ProfileAppsTable(bundleIDs: profile.bundleIDs) { bundleIDs in
                    var changed = profile
                    changed.bundleIDs = bundleIDs
                    save(changed)
                }
            }
        }
        .padding(.top, Brand.Spacing.xl)
    }

    /// A field of the profile, saved through the model on every change.
    private func binding<Value>(_ keyPath: WritableKeyPath<AppProfile, Value>) -> Binding<Value> {
        Binding(
            get: { profile[keyPath: keyPath] },
            set: { value in
                var changed = profile
                changed[keyPath: keyPath] = value
                save(changed)
            })
    }

    /// The extra instruction, nil when it is empty.
    private var instruction: Binding<String> {
        Binding(
            get: { profile.prompt ?? "" },
            set: { text in
                var changed = profile
                changed.prompt = text.isEmpty ? nil : text
                save(changed)
            })
    }
}
