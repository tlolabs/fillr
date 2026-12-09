import AppKit
import BackgroundPlanning
import BackgroundProfiling
import Combine
import Foundation
import UniformTypeIdentifiers

/// Owns the GUI background job independently of folder allocation.
@MainActor
final class BackgroundController: ObservableObject {
    let profiler: BackgroundProfiler
    @Published private(set) var mediaRoot: URL?
    @Published private(set) var project: URL?
    @Published private(set) var intro: URL?
    @Published private(set) var psd: URL?
    @Published var showDate = Date()
    @Published private(set) var isRendering = false
    @Published private(set) var isPreparing = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = "Choose the Chabot media folder, intro video, and text crawl PSD."
    @Published private(set) var lastOutput: URL?
    @Published private(set) var lastBenchmarkDirectory: URL?
    @Published var presentsBuilder = false
    @Published var error: String?
    @Published private(set) var isBusy = false
    @Published private(set) var footagePlan: BackgroundFootagePlan?
    @Published private(set) var useAllFootage = true
    @Published private(set) var collectionSelected = false
    private let defaults: UserDefaults
    private let workRoot: URL?
    private var observation: AnyCancellable?
    private var cancellation: BackgroundCancellation?
    private var preparation: Task<Data, Error>?
    private var activeRenderID: UUID?
    private var benchmarkPreparationCancellation: BackgroundCancellation?
    private var usesProjectOverride = false
    private var latestCollectionPlan: BackgroundFootagePlan?
    private var hasCollection = false
    private var hasCollectionConfiguration = false
    private var lastResolvedCollectionPlan: BackgroundFootagePlan?

    var canBuild: Bool {
        mediaRoot != nil && intro != nil && psd != nil && !isBusy
            && (footagePlan != nil || (!collectionSelected && project != nil))
    }

    func configureCollection(plan: BackgroundFootagePlan?, useAllFootage: Bool, selected: Bool) {
        guard !isBusy else { return }
        let resolvedPlanChanged = plan != nil && lastResolvedCollectionPlan != nil && plan != lastResolvedCollectionPlan
        let durationChanged = hasCollectionConfiguration && self.useAllFootage != useAllFootage
        let selectionChanged = hasCollectionConfiguration && hasCollection != selected
        hasCollectionConfiguration = true
        // Startup and refresh can briefly have no ready plan. Establish the
        // first resolved plan without invalidating an unchanged saved benchmark.
        if let plan { lastResolvedCollectionPlan = plan }
        latestCollectionPlan = plan
        hasCollection = selected
        if self.useAllFootage != useAllFootage { self.useAllFootage = useAllFootage }
        if durationChanged || (!usesProjectOverride && (resolvedPlanChanged || selectionChanged)) {
            profiler.markWorkloadChanged()
        }
        guard !usesProjectOverride else { return }
        if footagePlan != plan { footagePlan = plan }
        if collectionSelected != selected { collectionSelected = selected }
    }

    func useCurrentCollection() {
        guard !isBusy else { return }
        if collectionSelected != hasCollection || footagePlan != latestCollectionPlan {
            profiler.markWorkloadChanged()
        }
        usesProjectOverride = false
        if footagePlan != latestCollectionPlan { footagePlan = latestCollectionPlan }
        if collectionSelected != hasCollection { collectionSelected = hasCollection }
    }

    init(defaults: UserDefaults = .standard, workRoot: URL? = nil) {
        self.defaults = defaults
        self.workRoot = workRoot
        profiler = BackgroundProfiler(defaults: defaults, scanHardwareOnInit: false)
        let savedRoot = defaults.string(forKey: "background.mediaRoot").map { URL(fileURLWithPath: $0) }
        mediaRoot = savedRoot
        project = defaults.string(forKey: "background.project").map { URL(fileURLWithPath: $0) }
        intro = defaults.string(forKey: "background.intro").map { URL(fileURLWithPath: $0) }
        psd = defaults.string(forKey: "background.psd").map { URL(fileURLWithPath: $0) }
            ?? savedRoot.flatMap(Self.legacyPSD)
        observation = Publishers.CombineLatest3($isRendering, $isPreparing, profiler.$isBusy)
            .map { $0 || $1 || $2 }
            .removeDuplicates()
            .sink { [weak self] busy in self?.isBusy = busy }
    }

    func useDownloadFolderIfNeeded(_ url: URL?) {
        guard mediaRoot == nil, let url else { return }
        setMediaRoot(url)
    }

    func chooseMediaRoot() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose the Chabot media folder"
        panel.message = "Choose the CNN Downloads folder containing the Chabot background project and footage."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = mediaRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setMediaRoot(url)
    }

    private func setMediaRoot(_ url: URL) {
        if mediaRoot?.standardizedFileURL != url.standardizedFileURL { profiler.markWorkloadChanged() }
        mediaRoot = url
        defaults.set(url.path, forKey: "background.mediaRoot")
        if defaults.string(forKey: "background.psd") == nil { psd = Self.legacyPSD(in: url) }
        let candidate = url.appendingPathComponent("Chabot News Backgrounds/CC 2027/Footage.prproj")
        if FileManager.default.fileExists(atPath: candidate.path) {
            project = candidate
            defaults.set(candidate.path, forKey: "background.project")
        } else {
            project = nil
            defaults.removeObject(forKey: "background.project")
        }
    }

    func chooseProject() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose the Chabot Footage Premiere project"
        panel.allowedContentTypes = [UTType(filenameExtension: "prproj") ?? .data]
        panel.directoryURL = mediaRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        useProject(url)
    }

    func useProject(_ url: URL) {
        guard !isBusy else { return }
        if project?.standardizedFileURL != url.standardizedFileURL || footagePlan != nil || collectionSelected {
            profiler.markWorkloadChanged()
        }
        if project != url { project = url }
        usesProjectOverride = true
        if footagePlan != nil { footagePlan = nil }
        if collectionSelected { collectionSelected = false }
        defaults.set(url.path, forKey: "background.project")
    }

    func chooseIntro() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose the Comp 1 intro video"
        panel.allowedContentTypes = [.movie, .mpeg, .mpeg4Movie, .quickTimeMovie]
        panel.directoryURL = mediaRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if intro?.standardizedFileURL != url.standardizedFileURL { profiler.markWorkloadChanged() }
        intro = url
        defaults.set(url.path, forKey: "background.intro")
    }

    func choosePSD() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose the text crawl PSD"
        panel.allowedContentTypes = [UTType(filenameExtension: "psd") ?? UTType(importedAs: "com.adobe.photoshop-image", conformingTo: .image)]
        panel.directoryURL = psd?.deletingLastPathComponent() ?? mediaRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        usePSD(url)
    }

    func usePSD(_ url: URL) {
        guard !isBusy else { return }
        if psd?.standardizedFileURL != url.standardizedFileURL { profiler.markWorkloadChanged() }
        psd = url
        defaults.set(url.path, forKey: "background.psd")
    }

    private static func legacyPSD(in root: URL) -> URL? {
        let candidate = root.appendingPathComponent("Chabot News Backgrounds/Text Crawl.psd")
        let source = candidate.resolvingSymlinksInPath()
        guard (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return candidate
    }

    func runBenchmark(_ mode: BackgroundBenchmarkMode) {
        guard !isBusy else { return }
        isPreparing = true
        error = nil
        status = "Preparing benchmark footage…"
        let inputs = captureInputs()
        let token = BackgroundCancellation()
        benchmarkPreparationCancellation = token
        Task {
            defer { preparation = nil; benchmarkPreparationCancellation = nil; isPreparing = false }
            do {
                guard !token.isCancelled else { throw CancellationError() }
                let directory = try Self.makeWorkDirectory(category: "Benchmarks", root: workRoot)
                var job: Data?
                if let inputs, [inputs.mediaRoot, inputs.intro, inputs.psd].allSatisfy({
                    FileManager.default.fileExists(atPath: $0.path)
                }), inputs.footagePlan != nil || inputs.project.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
                    let task = Task.detached(priority: .userInitiated) {
                        try Self.prepare(inputs, directory: directory.appendingPathComponent("artwork"))
                    }
                    preparation = task
                    job = try await task.value
                }
                guard !token.isCancelled else { throw CancellationError() }
                preparation = nil
                lastBenchmarkDirectory = directory
                status = "Benchmark running…"
                await profiler.runBenchmark(job: job, sourceDirectory: mediaRoot, mode: mode, workDirectory: directory)
                status = profiler.status
            } catch {
                self.error = token.isCancelled ? nil : error.localizedDescription
                status = token.isCancelled ? "Benchmark cancelled." : "Benchmark preparation stopped."
            }
        }
    }

    func chooseOutputAndBuild() {
        guard canBuild else { return }
        let panel = NSSavePanel()
        panel.title = "Build Chabot Background"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "Chabot News Background \(Self.dateString(showDate)).mp4"
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let output = panel.url else { return }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            error = "Choose a new filename. Existing background movies are preserved."
            return
        }
        build(to: output)
    }

    func build(to output: URL) {
        guard canBuild, let inputs = captureInputs() else { return }
        if profiler.hardware == nil { profiler.refreshHardware() }
        isRendering = true
        progress = 0
        error = nil
        status = "Preparing the Chabot background…"
        let token = BackgroundCancellation()
        let renderID = UUID()
        activeRenderID = renderID
        cancellation = token
        let settings = profiler.effectiveSettings
        Task {
            defer { activeRenderID = nil; isRendering = false; cancellation = nil; preparation = nil }
            do {
                let directory = try Self.makeWorkDirectory(category: "Renders", root: workRoot)
                let task = Task.detached(priority: .userInitiated) {
                    try Self.prepare(inputs, directory: directory.appendingPathComponent("artwork"))
                }
                preparation = task
                let job = try await task.value
                guard !token.isCancelled else { throw CancellationError() }
                try job.write(to: directory.appendingPathComponent("job.json"), options: .atomic)
                status = "Rendering Chabot background…"
                let progressHandler: @Sendable (Int, Int) -> Void = { [self] completed, total in
                    Task { @MainActor [self] in
                        guard self.activeRenderID == renderID else { return }
                        self.progress = total > 0 ? Double(completed) / Double(total) : 0
                        self.status = completed >= total
                            ? "Verifying the complete background…"
                            : "Rendering frame \(completed.formatted()) of \(total.formatted())…"
                    }
                }
                let report = try await Task.detached(priority: .userInitiated) {
                    try NativeBackgroundClient.render(job: job, output: output, settings: settings,
                        cancellation: token, progress: progressHandler)
                }.value
                try report.jsonData.write(to: directory.appendingPathComponent("report.json"), options: .atomic)
                guard report.success else {
                    throw BackgroundProfilingError.native(report.error ?? "The background did not pass complete output verification.")
                }
                lastOutput = output
                progress = 1
                status = "Background complete and verified."
            } catch {
                self.error = error is CancellationError ? nil : error.localizedDescription
                status = token.isCancelled ? "Background build cancelled." : "Background build failed."
            }
        }
    }

    func cancel() {
        benchmarkPreparationCancellation?.cancel()
        preparation?.cancel()
        cancellation?.cancel()
        profiler.cancel()
    }

    func revealOutput() {
        if let lastOutput { NSWorkspace.shared.activateFileViewerSelecting([lastOutput]) }
    }

    func revealBenchmark() {
        if let lastBenchmarkDirectory { NSWorkspace.shared.open(lastBenchmarkDirectory) }
    }

    private struct Inputs: Sendable {
        let project: URL?
        let mediaRoot: URL
        let intro: URL
        let psd: URL
        let date: Date
        let footagePlan: BackgroundFootagePlan?
        let useAllFootage: Bool
    }

    private func captureInputs() -> Inputs? {
        guard let mediaRoot, let intro, let psd,
              footagePlan != nil || (!collectionSelected && project != nil) else { return nil }
        return Inputs(project: project, mediaRoot: mediaRoot, intro: intro, psd: psd, date: showDate,
            footagePlan: footagePlan, useAllFootage: useAllFootage)
    }

    nonisolated private static func prepare(_ inputs: Inputs, directory: URL) throws -> Data {
        try Task.checkCancellation()
        let data = try BackgroundProjectPlanner.prepare(project: inputs.project, mediaRoot: inputs.mediaRoot,
            intro: inputs.intro, psd: inputs.psd, showDate: inputs.date, workDirectory: directory, frames: 17_982,
            useAllFootage: inputs.useAllFootage, footagePlan: inputs.footagePlan,
            probe: { try NativeBackgroundClient.probe($0) })
        try Task.checkCancellation()
        return data
    }

    nonisolated private static func makeWorkDirectory(category: String, root: URL?) throws -> URL {
        let root = try root ?? FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = root.appendingPathComponent("FILLR/Background/\(category)/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    nonisolated static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
