import Foundation
@testable import FILLR
import XCTest

final class DownloadCompanionTests: XCTestCase {
    private final class ScanState: @unchecked Sendable {
        var time: TimeInterval = 0
        var converted: [String] = []
    }

    func testUnrelatedMarkersDoNotDelayConversion() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("fillr-companion-test-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }

        for name in ["clip.mpg", "pending.mpg", "#work_file#other-clip.mpg", "another-clip.mpg.part",
                     "#ChkPt_FiLe#PENDING.MPG.PART"] {
            try Data("test download".utf8).write(to: root.appendingPathComponent(name))
        }

        let state = ScanState()
        let worker = DownloadTranscodeWorker(root: root, now: { state.time }, closed: { _ in true }, transcode: { source, output, _ in
            state.converted.append(source.lastPathComponent)
            try Data("converted video".utf8).write(to: output)
            return "mpeg1video"
        })
        try worker.scan { _, _ in }
        state.time = 31
        try worker.scan { _, _ in }

        XCTAssertEqual(state.converted, ["clip.mpg"])
    }
}
