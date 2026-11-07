import AwaazSpeech
import Testing

@testable import Awaaz

/// The speech model row's detail matches what the row offers.
@Suite struct SpeechRowDetailTests {
    @Test func aFailedDownloadNoLongerSaysItIsDownloading() {
        let detail = OnboardingModel.speechRowDetail(.notInstalled, failed: true)
        #expect(detail == "The download did not finish. Download to try again.")
    }

    @Test func aDownloadUnderWaySaysSo() {
        #expect(
            OnboardingModel.speechRowDetail(.notInstalled, failed: false)
                == "Downloading from Apple in the background.")
        #expect(
            OnboardingModel.speechRowDetail(.downloading, failed: false)
                == "Downloading from Apple in the background.")
    }
}
