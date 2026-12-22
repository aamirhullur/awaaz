import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D420
    @MainActor
    @Suite("Notice snapshots")
    struct NoticeSnapshots {
        private static let notices: [String: PreviewNotice] = [
            "one": .tookOut(["on Monday, no wait,"], ownsKeys: true),
            "several": .tookOut(LayoutCollisions.manyWords, ownsKeys: true),
            "noKeys": .tookOut(["on Monday, no wait,"], ownsKeys: false),
            "wordsBack": .wordsBack,
        ]

        @Test(arguments: ["one", "several", "noKeys", "wordsBack"])
        func tookOut(name: String) async throws {
            let notice = try #require(Self.notices[name])
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.autoHides = false
                model.phase = .notice(notice)
                model.isPresented = true
                Snapshots.assertScreens(
                    PreviewView(model: model).padding(24),
                    size: .width(Brand.Panel.cardWidth + 48), named: name)
            }
        }
    }
}
