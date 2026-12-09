import Foundation
@testable import FILLR
import XCTest

final class SecondDownloadAuditTests: XCTestCase {
    private final class Clock: @unchecked Sendable {
        var value: TimeInterval = 0
        var converted: [String] = []
    }

    private func withFolder(_ procedure: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("fillr-second-test-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try procedure(root)
    }

    func testCompletedFilenameCanContainMarkerSubstring() throws {
        try withFolder { root in
            let source = root.appendingPathComponent("community.participation.mpg")
            try Data("offline fixture".utf8).write(to: source)
            let state = Clock()
            let worker = DownloadTranscodeWorker(root: root, now: { state.value }, closed: { _ in true },
                transcode: { source, output, _ in
                    state.converted.append(source.lastPathComponent)
                    try Data("verified fixture".utf8).write(to: output)
                    return "mpeg1video"
                }, trash: { _ in XCTFail("No real Trash operations"); return "" })
            try worker.scan { _, _ in }
            state.value = 31
            try worker.scan { _, _ in }
            XCTAssertEqual(state.converted, [source.lastPathComponent])
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        }
    }

    func testSpeedObserverRecognizesChainedTemporaryExtensions() throws {
        try withFolder { root in
            let work = root.appendingPathComponent("clip.MPG.PART.TMP")
            try Data("abcd".utf8).write(to: work)
            let observer = DownloadSpeedObserver(root: root)
            XCTAssertTrue(try observer.sample(now: 0).isEmpty)
            let handle = try FileHandle(forWritingTo: work)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("efgh".utf8))
            try handle.close()
            let active = try observer.sample(now: 2)
            XCTAssertEqual(active.map(\.filename), ["clip.MPG"])
            XCTAssertEqual(active.map(\.observed_bytes), [4])
        }
    }

    func testBenchmarkSteadySettlingFolderScan() throws {
        guard ProcessInfo.processInfo.environment["FILLR_SECOND_SCAN_BENCHMARK"] == "1" else {
            throw XCTSkip("Opt-in timing on synthetic temp files")
        }
        try withFolder { root in
            for index in 0..<160 {
                try Data("not media".utf8).write(to: root.appendingPathComponent("camera-\(index).mpg"))
            }
            for index in 0..<80 {
                try Data().write(to: root.appendingPathComponent("camera-\(index).mpg.part"))
            }
            let worker = DownloadTranscodeWorker(root: root, now: { 0 }, closed: { _ in false },
                transcode: { _, _, _ in throw NSError(domain: "unexpected transcode", code: 1) })
            try worker.scan { _, _ in }
            var samples: [Double] = []
            for _ in 0..<11 {
                let start = ProcessInfo.processInfo.systemUptime
                try worker.scan { _, _ in }
                samples.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            print("SETTLING_SCAN median_ms=\(samples.sorted()[5])")
        }
    }
}
