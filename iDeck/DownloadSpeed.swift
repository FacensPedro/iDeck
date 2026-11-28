import Foundation

/// iDeck uses bounded, predictable download queues, sized per store.
/// 3.1: by the device's memory. Devices with 8 GB or more (they report about 7.5 GB and
/// up) fetch more in parallel, so downloads go faster; devices with less fetch less at
/// once, so the download stays within their memory and takes longer.
enum DownloadSpeed {
    /// 8 GB or more of RAM (an 8 GB device reports a little under 8 GB).
    static let highMemory = ProcessInfo.processInfo.physicalMemory >= 7_500_000_000
    static func tier(_ high: Int, _ low: Int) -> Int { highMemory ? high : low }

    /// Parallel Steam chunk requests on the device (a chunk is about 1 MB, so 72 keep
    /// about 72 MB in flight), and the connections one content server may hold. Valve fixes
    /// the chunk size; only their number is iDeck's.
    static let steamChunks = tier(160, 40)
    static let steamConnections = tier(192, 64)

    /// Epic chunks (about 1 MB each) fetched ahead of the writer: at most ~48 MB of
    /// chunks in flight on the base tier. Epic fixes the chunk size.
    static let epicWindow = tier(144, 24)
    static let epicConnections = tier(128, 32)

    /// EA: files fetched at once, ranges of one large file fetched at once, and the
    /// connections to EA's CDN they share.
    static let eaFiles = tier(32, 8)
    static let eaSegments = tier(48, 12)
    static let eaConnections = tier(256, 64)
    /// Whole-range requests in flight across all files (EARangeGate). Fewer than the
    /// connections, so none waits inside URLSession, where its timeout would run; the
    /// rest of the connections serve the small files' streams. Each holds one 4 MB range
    /// until written: 64 keep at most 256 MB of 4 MB ranges, only while downloading.
    static let eaRangeRequests = tier(64, 16)

    /// GOG: files fetched at once, and chunks of one file fetched ahead of its writer
    /// (they are written in order). A game that is one large archive used to download
    /// one chunk at a time. Connections cover both.
    static let gogFiles = tier(16, 4)
    static let gogChunksPerFile = tier(12, 4)
    static let gogConnections = tier(160, 32)
}

    
/// Estimates remaining transfer time only from measured bytes and throughput.
/// Never presents an invented ETA while preparing, paused, or verifying files.
enum DownloadETA {
    static func seconds(done: UInt64, total: UInt64, bytesPerSecond: Double) -> Int? {
        guard total > 0, done < total, bytesPerSecond.isFinite, bytesPerSecond > 1_024 else { return nil }
        let remaining = Double(total - done) / bytesPerSecond
        guard remaining.isFinite, remaining >= 0, remaining <= 7 * 24 * 3600 else { return nil }
        return max(1, Int(ceil(remaining)))
    }

    static func label(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3_600 { return "\(seconds / 60)m" }
        if seconds < 86_400 { return "\(seconds / 3_600)h \(seconds % 3_600 / 60)m" }
        return "\(seconds / 86_400)d \(seconds % 86_400 / 3_600)h"
    }
}

/// Download speed and problems in iDeck's log, which Bugs & logs reads: one line every
/// 15 s per running download (bytes done, total and the speed over those seconds), one
/// when it ends with its average speed, and the reason when it fails.
enum DownloadLog {
    private struct Sample { var name: String; var started: Date; var startBytes: UInt64; var time: Date; var bytes: UInt64; var total: UInt64 }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var samples: [String: Sample] = [:]  // guarded by lock
    static let interval: TimeInterval = 15

    static func gigabytes(_ bytes: UInt64) -> String { String(format: "%.2f GB", Double(bytes) / 1_000_000_000) }

    static func megabytesPerSecond(_ bytes: UInt64, _ seconds: TimeInterval) -> String {
        String(format: "%.1f MB/s", seconds > 0 ? Double(bytes) / 1_000_000 / seconds : 0)
    }

    /// When each download last received data, for the stall check.
    nonisolated(unsafe) private static var lastData: [String: (name: String, bytes: UInt64, time: Date, reported: Bool)] = [:]  // guarded by lock
    nonisolated(unsafe) private static var watchdog: DispatchSourceTimer?  // guarded by lock
    static let stallSeconds: TimeInterval = 20

    /// Every 10 s: a download with no new data for `stallSeconds` is written to the log
    /// once, and again when data flows again, so "starts, stops, continues" shows when
    /// and for how long.
    private static func startWatchdogLocked() {
        guard watchdog == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 10, repeating: 10)
        timer.setEventHandler {
            let now = Date()
            var lines: [String] = []
            lock.lock()
            for (store, entry) in lastData where !entry.reported && now.timeIntervalSince(entry.time) >= stallSeconds {
                lastData[store]?.reported = true
                lines.append("[download] \(store) \"\(entry.name)\" no data for \(Int(now.timeIntervalSince(entry.time))) s at \(gigabytes(entry.bytes))")
            }
            if lastData.isEmpty { watchdog?.cancel(); watchdog = nil }
            lock.unlock()
            lines.forEach { AppLog.record($0) }
        }
        watchdog = timer
        timer.resume()
    }

    static func progress(store: String, name: String, done: UInt64, total: UInt64, now: Date = Date()) {
        lock.lock()
        var resumed: TimeInterval?
        if let last = lastData[store], last.name == name, done > last.bytes {
            if last.reported { resumed = now.timeIntervalSince(last.time) }
            lastData[store] = (name, done, now, false)
        } else if lastData[store]?.name != name {
            lastData[store] = (name, done, now, false)
        }
        startWatchdogLocked()
        if let resumed {
            lock.unlock()
            AppLog.record("[download] \(store) \"\(name)\" data again after \(Int(resumed)) s without")
            lock.lock()
        }
        guard var sample = samples[store], sample.name == name else {
            samples[store] = Sample(name: name, started: now, startBytes: done, time: now, bytes: done, total: total)
            lock.unlock()
            return
        }
        // Bytes taken back (a failed attempt is retried) keep the download's start:
        // restarting the sample here made its end read "2 GB in 0 s".
        guard done >= sample.bytes else {
            sample.bytes = done
            sample.time = now
            sample.startBytes = min(sample.startBytes, done)
            sample.total = total
            samples[store] = sample
            lock.unlock()
            return
        }
        samples[store]?.total = total
        sample.total = total
        let seconds = now.timeIntervalSince(sample.time)
        guard seconds >= interval else { lock.unlock(); return }
        let speed = megabytesPerSecond(done - sample.bytes, seconds)
        sample.time = now
        sample.bytes = done
        samples[store] = sample
        lock.unlock()
        AppLog.record("[download] \(store) \"\(name)\" \(gigabytes(done)) of \(gigabytes(total)), \(speed)")
    }

    static func ended(store: String, name: String, outcome: String, now: Date = Date()) {
        lock.lock()
        let sample = samples.removeValue(forKey: store)
        let last = lastData.removeValue(forKey: store)
        lock.unlock()
        var line = "[download] \(store) \"\(name)\" \(outcome)"
        if let sample, sample.name == name {
            let seconds = now.timeIntervalSince(sample.started)
            let final = outcome == "finished" ? sample.total : (last?.bytes ?? sample.bytes)
            let transferred = final - min(final, sample.startBytes)
            line += ", \(gigabytes(transferred)) in \(Int(seconds)) s, average \(megabytesPerSecond(transferred, seconds))"
        }
        AppLog.record(line)
    }
}

/// How often a download's progress reaches the interface. Downloaders report after
/// every chunk or file (hundreds of times a second on a fast link); each report
/// changed a @Published dictionary the whole library observes, so every cover,
/// card and sheet was rebuilt each time and the library stuttered while games
/// installed. A report passes when its phase or caption changed, when it is the
/// last one, or when `interval` has passed since the last one shown for that
/// download; the rest are dropped (the next one carries newer numbers anyway).
enum ProgressThrottle {
    static let interval: TimeInterval = 0.5
    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: [String: (time: TimeInterval, state: String)] = [:]  // guarded by lock

    static func allow(_ key: String, state: String = "", done: UInt64 = 0, total: UInt64 = 0) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock(); defer { lock.unlock() }
        let finished = total > 0 && done >= total
        if let previous = last[key], previous.state == state, !finished, now - previous.time < interval {
            return false
        }
        last[key] = (now, state)
        return true
    }

    /// Forgets a download, so its next report (a restart or resume) shows at once.
    static func reset(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        last[key] = nil
    }
}

/// iDeck: CPU work of downloads (decrypting, decompressing, checksums) on devices with
/// 6 GB of RAM or less. Those devices overheated while downloading: every chunk in
/// flight (72 for Steam) was decompressed at once, so all cores ran flat out in bursts.
/// The network side is unchanged (the same requests stay in flight, so the speed is the
/// same); only the CPU step after a chunk arrives waits for one of `slots`. Two cores
/// decompress far faster than a phone's connection delivers. Devices with 8 GB or more
/// are not limited.
enum DownloadCPU {
    static let limited = ProcessInfo.processInfo.physicalMemory <= 7 << 30
    static let slots = 2
    private static let gate = DownloadCPUGate(slots)

    static func run<T>(_ work: () throws -> T) async throws -> T {
        guard limited else { return try work() }
        await gate.acquire()
        defer { Task { await gate.release() } }
        try Task.checkCancellation()
        return try work()
    }
}

actor DownloadCPUGate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ slots: Int) { free = slots }

    func acquire() async {
        if free > 0 { free -= 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}
