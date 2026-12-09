import Foundation

/// Download progress can include source footage before its converted copy is
/// ready. The collection snapshot remains authoritative for folder creation.
struct DownloadFootageProgress {
    let availableMS: UInt64
    let remainingMS: UInt64
    let pendingConversionCount: Int

    init(collection: EngineSnapshot?, sources: EngineSnapshot?,
         conversionEnabled: Bool, targetMS: UInt64, retiredSources: Set<String> = []) {
        var available = collection?.available_ms ?? 0
        var pending = 0
        if conversionEnabled {
            // A settled collection usually has no eligible sources. Defer
            // the lookup table until a source actually needs a counterpart.
            var convertedNames: Set<String>?
            for source in sources?.clips ?? [] {
                // Snapshot filenames are basenames, so avoid resolving file URLs on UI reads.
                let ext = (source.filename as NSString).pathExtension.lowercased()
                guard ["mpg", "mpeg", "m2v"].contains(ext), source.duration_ms > 0,
                      !retiredSources.contains(source.filename) else { continue }
                if convertedNames == nil {
                    convertedNames = Set((collection?.clips ?? []).lazy.map(\.filename))
                }
                guard convertedNames?.contains(source.filename + ".ProResLT.mov") != true else { continue }
                let (sum, overflow) = available.addingReportingOverflow(source.duration_ms)
                available = overflow ? UInt64.max : sum
                pending += 1
            }
        }
        availableMS = available
        remainingMS = targetMS - min(available, targetMS)
        pendingConversionCount = pending
    }
}
