import AppKit
import Testing

@testable import Awaaz

@Suite struct AppStatusTests {
    @Test(arguments: [
        (TakeCoordinator.Activity.idle, false, AppStatus.idle),
        (.idle, true, .paused),
        (.listening, false, .listening),
        (.listening, true, .listening),
        (.writing, false, .writing),
        (.writing, true, .writing),
        (.error("no microphone"), false, .error),
        (.error("no microphone"), true, .error),
    ])
    func theIconFollowsTheTakeThenThePause(
        activity: TakeCoordinator.Activity, isPaused: Bool, expected: AppStatus
    ) {
        #expect(
            AppStatus(permissionsMissing: false, activity: activity, isPaused: isPaused)
                == expected)
    }

    @Test(arguments: [false, true])
    func missingPermissionsComeFirst(isPaused: Bool) {
        #expect(
            AppStatus(permissionsMissing: true, activity: .listening, isPaused: isPaused)
                == .attention)
    }

    @Test func everyStatusHasItsOwnImageAndLabel() {
        let statuses: [AppStatus] = [
            .idle, .listening, .writing, .paused, .attention, .error,
        ]
        #expect(Set(statuses.map(\.imageName)).count == statuses.count)
        #expect(Set(statuses.map(\.accessibilityLabel)).count == statuses.count)
    }

    @Test func pausedIsTheBundledTemplate() {
        #expect(AppStatus.paused.imageName == Brand.Symbol.menuBarPaused)
        #expect(AppStatus.paused.accessibilityLabel == "awaaz, paused")
    }

    @MainActor
    @Test(arguments: [AppStatus.idle, .listening, .writing, .paused])
    func theImageIsATemplateAtBothScales(status: AppStatus) {
        let image = status.menuBarImage
        #expect(image.isTemplate)
        #expect(
            image.size == NSSize(width: Brand.MenuBar.iconSize, height: Brand.MenuBar.iconSize))
        #expect(Set(image.representations.map(\.pixelsWide)) == [18, 36])
    }

    @MainActor
    @Test(arguments: [AppStatus.attention, .error])
    func aSymbolStatusIsATemplateToo(status: AppStatus) {
        #expect(status.menuBarImage.isTemplate)
        #expect(status.menuBarImage.isValid)
    }
}
