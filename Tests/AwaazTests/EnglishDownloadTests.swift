import AwaazParakeet
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite struct EnglishDownloadTests {
    let model = URL(filePath: "/models/parakeet")

    private func download(_ location: ModelLocation, downloads: Bool) -> EnglishDownload {
        EnglishDownload(
            location: location, downloads: downloads,
            downloader: ModelDownloader(
                archive: .english, source: URL(filePath: "/nowhere.aar"),
                folder: URL(filePath: "/nowhere")))
    }

    /// The bundle's model wins: nothing to download or show, whatever the build says.
    @Test func aBundledModelNeedsNoDownload() {
        #expect(download(.bundled(model), downloads: true).phase == .notNeeded)
        #expect(download(.bundled(model), downloads: false).phase == .notNeeded)
    }

    @Test func aDownloadedModelIsReady() {
        #expect(download(.downloaded(model), downloads: true).phase == .ready)
    }

    @Test func aMissingModelWaitsOnlyInABuildThatDownloads() {
        #expect(download(.missing, downloads: true).phase == .waiting)
        // AWAAZ_NO_MODELS=1: Apple's recognizer hears every take, and nothing is fetched.
        #expect(download(.missing, downloads: false).phase == .notNeeded)
        #expect(!download(.missing, downloads: false).downloads)
    }

    @Test func aFailedLoadOffersARetry() {
        let download = EnglishDownload(showing: .preparing)
        download.loadFailed()
        #expect(download.phase == .failed("The model did not load."))
        download.loaded()
        #expect(download.phase == .ready)
    }

    @Test func everyFailureSaysWhyInASentence() {
        let failures: [ModelDownloader.Failure] = [
            .offline, .interrupted, .damaged, .server(503),
            .disk("The models folder cannot be written."),
        ]
        for failure in failures {
            let message = EnglishDownload.message(for: failure)
            #expect(message.hasSuffix("."))
            let ascii = message.allSatisfy(\.isASCII)
            #expect(ascii)
        }
    }

    @Test func theModelsFolderIsInTheDataFolderNotCaches() {
        let folder = EnglishModels.folder.path(percentEncoded: false)
        #expect(folder.contains("/Application Support/"))
        #expect(folder.hasSuffix("/models/"))
        #expect(!folder.contains("/Caches/"))
    }
}
