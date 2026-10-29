import AwaazCore
import SwiftUI

/// The Apps page of the window: the profiles on the left, each with its app's icon and level,
/// Everything else last; the selected one's level, sample take and settings on the right. Add an
/// app in the page header gives an app a profile of its own.
struct AppsPage: View {
    @Environment(AppState.self) private var appState
    @State private var selection: String?
    @State private var addingApp = false
    /// The profile the delete confirmation names; kept while the sheet leaves, so its title
    /// does not change on the way out.
    @State private var deleting: AppProfile?
    @State private var confirmingDelete = false

    /// The page on the profile `selection` names; `deleting`, for the offscreen UI tests,
    /// starts it asking whether to delete that profile.
    init(selection: String? = nil, deleting: AppProfile? = nil) {
        _selection = State(initialValue: selection)
        _deleting = State(initialValue: deleting)
        _confirmingDelete = State(initialValue: deleting != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(Page.apps.title, subtitle: Text("How dictation reads in each app")) {
                Button("Add an app", systemImage: Brand.Symbol.add) {
                    addingApp = true
                }
                .buttonStyle(.awaaz)
                .help("Give an app on this Mac a profile of its own")
                .accessibilityIdentifier("apps.addApp")
                .disabled(model.store == nil)
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            HStack(alignment: .top, spacing: Brand.Window.appsColumnGap) {
                profileList
                    .frame(width: Brand.Window.profileListWidth)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.leading, Brand.Window.pageMargin - Brand.Window.profileListInset)
        }
        .padding(.top, Brand.PageHeader.top)
        .flavorTitle(Page.apps.title)
        .sheet(isPresented: $addingApp) {
            AppChooserSheet(
                title: "Add an app",
                message: "Give it a profile of its own, so dictation reads its way there.",
                marked: profileOwners, identifier: "apps.addApp", choose: addApp)
        }
        .awaazConfirmation(
            Self.deleteConfirmation(for: deleting ?? .default), isPresented: $confirmingDelete
        ) {
            if let deleting {
                delete(id: deleting.id)
            }
        }
        .onAppear {
            openRequestedProfile()
            if selected == nil {
                selection = model.profiles.first?.id
            }
        }
        .onChange(of: appState.appsProfileID) {
            openRequestedProfile()
        }
    }

    /// Selects the profile a take's profile chip asked for, once, and clears the request.
    private func openRequestedProfile() {
        guard let id = appState.appsProfileID else { return }
        appState.appsProfileID = nil
        if model.profiles.contains(where: { $0.id == id }) {
            selection = id
        }
    }

    private var model: ProfilesModel {
        appState.profiles
    }

    private var selected: AppProfile? {
        model.profiles.first { $0.id == selection }
    }

    private var profileList: some View {
        List(model.profiles, selection: $selection) { profile in
            ProfileRow(profile: profile)
                .tag(profile.id)
                .listRowSeparator(.hidden)
                .contextMenu {
                    if ProfilesModel.canDelete(id: profile.id) {
                        Button("Delete Profile...", role: .destructive) {
                            confirmDelete(profile)
                        }
                    }
                }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("apps.profileList")
        .onDeleteCommand {
            if let selected {
                confirmDelete(selected)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let selected {
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Spacing.md) {
                    ProfileEditor(
                        profile: selected, save: model.save,
                        delete: ProfilesModel.canDelete(id: selected.id)
                            ? { confirmDelete(selected) } : nil)
                    if let error = model.error {
                        Text(error)
                            .font(Brand.Font.historyMeta)
                            .foregroundStyle(Brand.Color.danger)
                    }
                }
                .frame(maxWidth: Brand.Window.appsDetailMaxWidth, alignment: .leading)
                .padding(.trailing, Brand.Window.pageMargin)
                .padding(.bottom, Brand.Window.pageMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.store == nil)
        } else {
            AwaazEmptyState(
                title: "No profile selected", message: "Choose an app on the left.",
                symbol: Brand.Symbol.apps
            )
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// Selects the profile of the app the chooser picked: a new one named after it, or the one
    /// that already lists it.
    private func addApp(bundleID: String, name: String) {
        guard let id = model.add(app: bundleID, name: name) else { return }
        selection = id
    }

    /// What the chooser reads beside an app a profile already lists: In Terminal.
    private var profileOwners: [String: String] {
        var owners: [String: String] = [:]
        for profile in model.profiles where profile.id != AppProfile.default.id {
            for bundleID in profile.bundleIDs where owners[bundleID] == nil {
                owners[bundleID] = "In \(profile.name)"
            }
        }
        return owners
    }

    /// Asks before deleting a profile the person added; the built-in ones have nothing to ask.
    private func confirmDelete(_ profile: AppProfile) {
        guard ProfilesModel.canDelete(id: profile.id) else { return }
        deleting = profile
        confirmingDelete = true
    }

    /// What deleting a profile asks first: its name, and where its apps go.
    static func deleteConfirmation(for profile: AppProfile) -> AwaazConfirmation {
        let name =
            profile.name.lowercased().hasSuffix("profile")
            ? profile.name : "the \(profile.name) profile"
        let apps =
            switch profile.bundleIDs.count {
            case 0: "It covers no apps yet."
            case 1: "Its app goes back to the default level, under Everything else."
            default:
                "Its \(profile.bundleIDs.count) apps go back to the default level, under Everything else."
            }
        return AwaazConfirmation(
            title: "Delete \(name)?", message: "\(apps) This cannot be undone.",
            confirmTitle: "Delete", identifier: "apps.profile.delete.sheet")
    }

    /// Deletes a profile the person added and selects the neighbour that took its place.
    private func delete(id: String) {
        guard ProfilesModel.canDelete(id: id) else { return }
        let index = model.profiles.firstIndex { $0.id == id }
        model.delete(id: id)
        guard selection == id else { return }
        let remaining = model.profiles
        selection = index.map { remaining[min($0, remaining.count - 1)].id }
    }
}
