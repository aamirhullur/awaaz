import AppKit
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0017 D50
@MainActor @Suite struct FrontCallAppTests {
    typealias Front = FrontCallApp.Front

    static let ember = Front(pid: 41, bundleID: "com.example.ember", name: "Ember")
    static let inkpad = Front(pid: 42, bundleID: "com.example.inkpad", name: "Inkpad")
    static let facetime = Front(pid: 43, bundleID: "com.apple.FaceTime", name: "FaceTime")
    static let memos = Front(pid: 44, bundleID: "com.apple.VoiceMemos", name: "Voice Memos")
    static let awaaz = Front(pid: 45, bundleID: AppFlavor.prodBundleID, name: "awaaz")
    static let sparrow = Front(pid: 46, bundleID: "com.example.sparrow", name: "Sparrow")
    static let otherFacetime = Front(pid: 47, bundleID: facetime.bundleID, name: "FaceTime")

    static func app(_ front: Front) -> CallApp {
        CallApp(bundleID: front.bundleID, name: front.name)
    }

    static func tracker(browsers: Set<String> = [ember.bundleID]) -> FrontCallApp {
        var parts = FrontCallApp.Parts.quiet
        parts.isBrowser = { id, _ in browsers.contains(id) }
        return FrontCallApp(parts: parts)
    }

    @Test func withNothingInFrontYetAStartByHandRecordsEverything() {
        #expect(Self.tracker().start == .everyApp)
    }

    @Test func aBrowserInFrontIsWhatAStartByHandRecords() async {
        let front = Self.tracker()
        front.activated(Self.ember)
        await front.settled()
        #expect(front.start == .app(Self.app(Self.ember)))
    }

    @Test func aCallAppInFrontIsNamedAtOnce() {
        let front = Self.tracker()
        front.activated(Self.facetime)
        #expect(front.start == .app(Self.app(Self.facetime)))
    }

    @Test func anAppThatCannotHoldACallInFrontLeavesEverything() async {
        let front = Self.tracker()
        front.activated(Self.facetime)
        front.activated(Self.inkpad)
        await front.settled()
        #expect(front.start == .everyApp)
    }

    @Test func aRecorderInFrontIsNeverNamedEvenIfItLooksLikeABrowser() async {
        let front = Self.tracker(browsers: [Self.memos.bundleID])
        front.activated(Self.memos)
        await front.settled()
        #expect(front.start == .everyApp)
    }

    @Test func awaazInFrontKeepsTheAppBeforeIt() async {
        let front = Self.tracker()
        front.activated(Self.facetime)
        front.activated(Self.awaaz)
        await front.settled()
        #expect(front.start == .app(Self.app(Self.facetime)))
    }

    @Test func aBrowserAnswerThatLandsAfterAnotherAppCameForwardNamesNothing() async {
        let (opened, open) = AsyncStream<Void>.makeStream()
        let browser = Self.ember.bundleID
        var parts = FrontCallApp.Parts.quiet
        parts.isBrowser = { id, _ in
            guard id == browser else { return false }
            for await _ in opened { break }
            return true
        }
        let front = FrontCallApp(parts: parts)
        front.activated(Self.ember)
        front.activated(Self.inkpad)
        open.yield()
        open.finish()
        await front.settled()
        #expect(front.start == .everyApp)
    }

    @Test func theAppInFrontWhenFollowingBeginsCounts() {
        var parts = FrontCallApp.Parts.quiet
        parts.front = { Self.facetime }
        let front = FrontCallApp(parts: parts)
        front.follow()
        #expect(front.start == .app(Self.app(Self.facetime)))
        front.stop()
    }

    @Test func anAppComingForwardIsFollowedFromTheWorkspace() async {
        let workspace = NotificationCenter()
        var parts = FrontCallApp.Parts.quiet
        parts.workspace = workspace
        parts.front = { nil }
        parts.read = { _ in Self.facetime }
        let front = FrontCallApp(parts: parts)
        front.follow()
        workspace.post(
            name: NSWorkspace.didActivateApplicationNotification, object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
        #expect(await eventually { front.start == .app(Self.app(Self.facetime)) })
        front.stop()
    }

    @Test func anAppThatQuitsIsForgottenAndAnotherQuittingIsNot() {
        let front = Self.tracker()
        front.activated(Self.facetime)
        front.quit(Self.inkpad)
        #expect(front.start == .app(Self.app(Self.facetime)))
        front.quit(Self.facetime)
        #expect(front.start == .everyApp)
    }

    static func quitting(
        _ app: Front, isBrowser: @escaping (String, pid_t) async -> Bool = { _, _ in false }
    ) -> (FrontCallApp, quit: () async -> Void) {
        let workspace = NotificationCenter()
        let (reads, read) = AsyncStream<Void>.makeStream()
        var parts = FrontCallApp.Parts.quiet
        parts.workspace = workspace
        parts.isBrowser = isBrowser
        parts.read = { _ in
            read.yield()
            return app
        }
        let front = FrontCallApp(parts: parts)
        front.follow()
        let quit: () async -> Void = {
            workspace.post(
                name: NSWorkspace.didTerminateApplicationNotification, object: nil,
                userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
            for await _ in reads { break }
        }
        return (front, quit)
    }

    @Test func anAppThatQuitsWhileItIsReadIsNeverNamed() async {
        let (opened, open) = AsyncStream<Void>.makeStream()
        let browser = Self.sparrow.bundleID
        let (front, quit) = Self.quitting(Self.sparrow) { id, _ in
            for await _ in opened { break }
            return id == browser
        }
        front.activated(Self.sparrow)
        let stale = Task.immediate { await front.settled() }
        await quit()
        open.yield()
        open.finish()
        await stale.value
        #expect(front.start == .everyApp, "the read of an app that quit names nothing as it ends")
        front.stop()
    }

    @Test func anotherCopyOfTheAppInFrontQuittingLeavesItNamed() async {
        let (front, quit) = Self.quitting(Self.otherFacetime)
        front.activated(Self.facetime)
        await quit()
        #expect(front.start == .app(Self.app(Self.facetime)), "the copy in front still runs")
        front.stop()
    }

    @Test func anAppQuittingIsHeardFromTheWorkspace() async {
        let workspace = NotificationCenter()
        var parts = FrontCallApp.Parts.quiet
        parts.workspace = workspace
        parts.front = { Self.facetime }
        parts.read = { _ in Self.facetime }
        let front = FrontCallApp(parts: parts)
        front.follow()
        #expect(front.start == .app(Self.app(Self.facetime)))
        workspace.post(
            name: NSWorkspace.didTerminateApplicationNotification, object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
        #expect(await eventually { front.start == .everyApp })
        front.stop()
    }
}
