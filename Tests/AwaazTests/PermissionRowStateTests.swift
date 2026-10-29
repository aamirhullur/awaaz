import Testing

@testable import Awaaz

@Suite struct PermissionRowStateTests {
    @Test("only the check is granted")
    func grantedIsTheCheck() {
        #expect(PermissionRowState.granted("Granted").isGranted)
        #expect(!PermissionRowState.checking.isGranted)
        #expect(!PermissionRowState.action("Allow", prominent: true) {}.isGranted)
        #expect(!PermissionRowState.downloading.isGranted)
        #expect(!PermissionRowState.unavailable("Not supported").isGranted)
    }

    @Test("a button, the download or a reason is pending, so the check after it animates")
    func pendingStatesAnimateTheCheck() {
        #expect(PermissionRowState.action("Allow", prominent: true) {}.isPending)
        #expect(PermissionRowState.action("Open System Settings", prominent: false) {}.isPending)
        #expect(PermissionRowState.downloading.isPending)
        #expect(PermissionRowState.unavailable("Not supported").isPending)
    }

    @Test("reading the grant is not pending, so a check found on first read does not animate")
    func firstReadDoesNotAnimate() {
        #expect(!PermissionRowState.checking.isPending)
        #expect(!PermissionRowState.granted("Granted").isPending)
    }

    @Test("the Globe key status at Do Nothing is the check")
    func globeKeyDoNothing() {
        #expect(GlobeKeyUsage.doNothing.rowState {}.isGranted)
        #expect(!GlobeKeyUsage.doNothing.rowState {}.isPending)
    }

    @Test(
        "the Globe key status is pending until it is Do Nothing",
        arguments: [
            GlobeKeyUsage.showEmojiAndSymbols, .changeInputSource, .startDictation, .systemDefault,
        ])
    func globeKeyPending(usage: GlobeKeyUsage) {
        #expect(usage.rowState {}.isPending)
    }
}
