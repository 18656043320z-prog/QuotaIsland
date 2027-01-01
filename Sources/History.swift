import Foundation
import Darwin

/// All keys are local yyyy-MM-dd. An absent key means that there was no sample.
struct Activity {
    var days: [String: Double] = [:]
    var partial = false
}

/// Call from a background queue. No account clients, network requests or disk writes.
func loadActivity(_ id: String) -> Activity {
    let root = FileManager.default.homeDirectoryForCurrentUser
    return UsageHistory.shared.read(id, root: root, now: Date())
}

private final class UsageHistory: @unchecked Sendable {
    static let shared = UsageHistory()
    private let lock = NSLock()
    private let fm = FileManager.default
    private let iso = ISO8601DateFormatter()
    private let frac = ISO8601DateFormatter()
    private let date = DateFormatter()
    private var zone = ""
    private typealias Object = [String: Any]
    private struct Totals {
        var modified = Date.distantPast
        var size = 0
        var cursor = 0
        var skippingLongLine = false
        var last = 0
        var days: [String: Double] = [:]
        var partial = false
    }
    // Only counters, file offsets and dates survive a scan.
    private var memo: [URL: Totals] = [:]

    private init() {
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func read(_ id: String, root: URL, now: Date) -> Activity {
        lock.lock()
        defer { lock.unlock() }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        if zone != cal.timeZone.identifier {
            zone = cal.timeZone.identifier
            date.timeZone = cal.timeZone
            memo.removeAll()
        }
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -89, to: today)!
        let end = cal.date(byAdding: .day, value: 1, to: today)!
        switch id {
        case "Codex":
            return codex(root.appendingPathComponent(".codex"), start, end)
        case "Claude":
            return claude(root.appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json"), start, end)
        default: return Activity()
        }
    }

    private func claude(_ url: URL, _ start: Date, _ end: Date) -> Activity {
        guard let attrs = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              (attrs.fileSize ?? Int.max) < 4 * 1024 * 1024,
              let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? Object,
              obj["version"] as? Int == 2, let samples = obj["samples"] as? [Object] else { return Activity() }
        // Avoid combining the usage histories of different organizations.
        let current = samples.last?["org"] as? String
        var result = Activity()
        var latest: [String: Double] = [:]
        for s in samples where (s["org"] as? String) == current {
            guard let ms = s["t"] as? Double,
                  let n = (s["u"] as? Object)?["sd"] as? Double, (0...100).contains(n) else { continue }
            let dt = Date(timeIntervalSince1970: ms / 1000)
            if dt < start || dt >= end { continue }
            let day = date.string(from: dt)
            if ms >= latest[day, default: 0] {
                latest[day] = ms
                result.days[day] = n
            }
        }
        return result
    }

    private func codex(_ base: URL, _ start: Date, _ end: Date) -> Activity {
        var result = Activity()
        var files: [(URL, Date, Int)] = []
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        for dir in ["sessions", "archived_sessions"] {
            let root = base.appendingPathComponent(dir)
            guard fm.fileExists(atPath: root.path), let entries = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let f as URL in entries where f.pathExtension == "jsonl" && f.lastPathComponent.hasPrefix("rollout-") {
                guard let r = try? f.resourceValues(forKeys: Set(keys)),
                      r.isRegularFile == true, r.isSymbolicLink != true,
                      let t = r.contentModificationDate, t >= start,
                      let size = r.fileSize, size > 0 else { continue }
                files.append((f, t, size))
                if files.count >= 4096 { result.partial = true; break }
            }
        }
        var budget = 768 * 1024 * 1024
        var next: [URL: Totals] = [:]
        // One scratch buffer for the whole scan. Never keep a Data slice of a log.
        let bytes = 256 * 1024, maximumLine = 65536
        let scratch = UnsafeMutableRawPointer.allocate(byteCount: bytes + maximumLine, alignment: 16)
        defer { scratch.deallocate() }
        let first = date.string(from: start), after = date.string(from: end)
        for (url, modified, size) in files.sorted(by: { $0.1 > $1.1 }) {
            var item = memo[url] ?? Totals()
            if modified != item.modified || size != item.size {
                if size <= item.size || modified < item.modified { item = Totals() }
                let len = size - item.cursor
                if len > budget { result.partial = true; continue }
                budget -= len
                let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
                guard fd >= 0 else { result.partial = true; continue }
                defer { close(fd) }
                var offset = item.cursor
                var carried = 0
                while offset < size {
                    let count = pread(fd, scratch + carried, min(bytes, size - offset), off_t(offset))
                    if count < 0 && errno == EINTR { continue }
                    if count <= 0 { break }
                    offset += count
                    let end = carried + count
                    var first = 0
                    if item.skippingLongLine {
                        guard let eol = memchr(scratch, 10, end) else {
                            item.cursor = offset
                            continue
                        }
                        first = scratch.distance(to: eol) + 1
                        item.skippingLongLine = false
                    }
                    let complete = autoreleasepool {
                        scan(UnsafeRawBufferPointer(start: scratch + first, count: end - first), &item)
                    }
                    let used = first + complete
                    carried = end - used
                    if carried > maximumLine {
                        // These are typically attachments. Don't keep or parse their bodies.
                        item.skippingLongLine = true
                        carried = 0
                    } else if carried > 0 && used > 0 {
                        memmove(scratch, scratch + used, carried)
                    }
                    item.cursor = offset - carried
                }
                if offset != size { result.partial = true; continue }
                item.modified = modified
                item.size = size
            }
            next[url] = item
            if item.partial { result.partial = true }
            for (d, n) in item.days where d >= first && d < after {
                result.days[d, default: 0] += n
            }
        }
        memo = next
        return result
    }

    /// Only deserialize short token-count event records. Ignore incomplete trailing lines.
    private func scan(_ b: UnsafeRawBufferPointer, _ item: inout Totals) -> Int {
        let key = "\"type\":\"token_count\""
        guard let start = b.baseAddress else { return 0 }
        var pos = 0
        while pos < b.count, let nl = memchr(start + pos, 10, b.count - pos) {
            let len = (start + pos).distance(to: UnsafeRawPointer(nl))
            let row = start + pos
            pos += len + 1
            guard len >= 60, len <= 65536,
                  memmem(row, min(250, len), key, key.utf8.count) != nil else { continue }
            let raw = Data(bytes: row, count: len)
            guard let obj = (try? JSONSerialization.jsonObject(with: raw)) as? Object,
                  obj["type"] as? String == "event_msg",
                  let p = obj["payload"] as? Object, p["type"] as? String == "token_count",
                  let info = p["info"] as? Object,
                  let total = (info["total_token_usage"] as? Object)?["total_tokens"] as? Int, total >= 0 else { continue }
            let last = (info["last_token_usage"] as? Object)?["total_tokens"] as? Int
            let prev = item.last
            item.last = total
            // Forked rollouts start with an inherited parent total and last turn.
            // A repeated total is a rate-limit update, not additional usage.
            if total == prev || (prev == 0 && total != last) { continue }
            let delta = total > prev ? total - prev : (last ?? 0)
            guard delta > 0, let stamp = obj["timestamp"] as? String,
                  let dt = frac.date(from: stamp) ?? iso.date(from: stamp) else { item.partial = true; continue }
            item.days[date.string(from: dt), default: 0] += Double(delta)
        }
        return pos
    }
}
