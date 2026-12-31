import Foundation

/// Counts every AI call on this device (0.67) and reads what the user's other devices counted. Each device writes only its own file.
@MainActor
final class UsageLog: ObservableObject {
    static let shared = UsageLog()

    @Published private(set) var mine = UsageFile()
    @Published private(set) var others: [UsageFile] = []
    private var directory: URL?
    /// This device's file was read, or isn't there. Until then calls are counted in memory and nothing is written over it.
    private var ready = false
    private let keep: UserDefaults
    private static let queue = DispatchQueue(label: "recaplaps.usage", qos: .utility)

    init(keep: UserDefaults = .standard) { self.keep = keep }

    private var device: String {
        if let d = keep.string(forKey: "usageDevice") { return d }
        let d = UUID().uuidString
        keep.set(d, forKey: "usageDevice")
        return d
    }
    private var name: String { "usage-\(device).json" }

    var files: [UsageFile] { [mine] + others }
    var book: UsageBook { UsageBook(rows: files.flatMap(\.rows)) }

    /// Called whenever the meetings are read.
    func read(_ dir: URL) {
        guard !Demo.isOn else { if mine.rows.isEmpty { mine = Self.sample() }; return }
        let moved = directory != dir
        directory = dir
        let all = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        if !ready {
            let url = dir.appendingPathComponent(name), coming = FileManager.default.fileExists(atPath: dir.appendingPathComponent("." + name + ".icloud").path)
            if let data = try? Data(contentsOf: url) {
                if var f = try? MeetingStore.decoder.decode(UsageFile.self, from: data) {
                    for r in mine.rows { f.add(r) }
                    if (mine.tellSetAt ?? .distantPast) > (f.tellSetAt ?? .distantPast) { f.tellAt = mine.tellAt; f.tellSetAt = mine.tellSetAt }
                    f.toldOK = Array(Set((f.toldOK ?? []) + (mine.toldOK ?? []))).sorted()
                    mine = f
                } else {
                    // One that can't be understood stays as it is; this device starts another.
                    keep.set(UUID().uuidString, forKey: "usageDevice")
                }
                ready = true
            } else if !coming, !FileManager.default.fileExists(atPath: url.path) { ready = true }
            if ready, !mine.rows.isEmpty { save() }
        } else if moved { save() }
        let found = all.filter { $0.lastPathComponent.hasPrefix("usage-") && $0.pathExtension == "json" && $0.lastPathComponent != name }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? MeetingStore.decoder.decode(UsageFile.self, from: $0) } }
        if found != others { others = found }
    }

    func add(_ r: UsageRow) {
        guard !Demo.isOn else { return }
        mine.add(r)
        save()
    }

    private func save() {
        guard ready, let directory else { return }
        mine = mine.trimmed(now: Date())
        guard let data = try? MeetingStore.encoder.encode(mine) else { return }
        let url = directory.appendingPathComponent(name)
        Self.queue.async { try? data.write(to: url, options: .atomic) }
    }

    /// Waits for what's being written (tests).
    func finishWriting() { Self.queue.sync {} }

    // MARK: Tell me at

    var tellAt: Int? { files.filter { $0.tellSetAt != nil }.max { $0.tellSetAt! < $1.tellSetAt! }?.tellAt }

    func tell(at amount: Int?) {
        mine.tellAt = amount
        // Never before another device's: the newest answer counts.
        mine.tellSetAt = max(Date(), (files.compactMap(\.tellSetAt).max() ?? .distantPast).addingTimeInterval(1))
        save()
    }

    /// The amount the month has passed and the user hasn't said OK to.
    func passed(_ now: Date) -> Int? {
        guard let t = tellAt, book.month(UsageBook.month(now)).cost >= t * 1_000_000, !files.contains(where: { $0.toldOK?.contains(Self.key(t, now)) == true }) else { return nil }
        return t
    }

    func ok(_ amount: Int, _ now: Date) {
        mine.toldOK = Array(((mine.toldOK ?? []) + [Self.key(amount, now)]).suffix(24))
        save()
    }

    private static func key(_ t: Int, _ now: Date) -> String { UsageBook.month(now) + " \(t)" }

    /// For the pictures: made-up numbers.
    private static func sample() -> UsageFile {
        var f = UsageFile()
        let now = Date(), c = Calendar.current
        for i in 0..<62 {
            guard let d = c.date(byAdding: .day, value: -i, to: now) else { continue }
            let w = c.component(.weekday, from: d), busy = w == 1 || w == 7 ? 1 : 3 + (i * 5) % 4, day = UsageBook.day(d)
            f.add(UsageRow(day: day, job: "day", times: 1, byItself: i % 3 == 0 ? 0 : 1, same: i % 4 == 1 ? 1 : 0, read: 40_000, written: 6_400, readCost: 160_000, writtenCost: 128_000, sameCost: i % 4 == 1 ? 288_000 : 0))
            f.add(UsageRow(day: day, job: "brief", times: busy, read: 9_000 * busy, written: 900 * busy, readCost: 14_000 * busy, writtenCost: 9_000 * busy))
            f.add(UsageRow(day: day, job: "summary", times: busy / 3, read: 20_000 * (busy / 3), written: 4_000 * (busy / 3), readCost: 80_000 * (busy / 3), writtenCost: 80_000 * (busy / 3)))
            f.add(UsageRow(day: day, job: "ask", times: 1, read: 12_000, written: 700, readCost: 40_000, writtenCost: 14_000))
            if i % 5 == 0 { f.add(UsageRow(day: day, job: "report", times: 1, read: 15_000, written: 1_500, readCost: 60_000, writtenCost: 30_000)) }
        }
        if Demo.screen == "p-usage-told" { f.tellAt = 5; f.tellSetAt = now }
        return f
    }

    /// For the pictures: the sample meeting's own.
    func sampleMeeting(_ id: UUID) {
        guard Demo.isOn, book.of(meeting: id).isEmpty else { return }
        let day = UsageBook.day(Date())
        mine.add(UsageRow(day: day, job: "summary", meeting: id, times: 1, read: 26_000, written: 5_800, readCost: 104_000, writtenCost: 116_000))
        mine.add(UsageRow(day: day, job: "brief", meeting: id, times: 5, read: 55_000, written: 5_000, readCost: 110_000, writtenCost: 50_000))
        mine.add(UsageRow(day: day, job: "status", meeting: id, times: 1, byItself: 1, read: 30_000, written: 4_000, readCost: 60_000, writtenCost: 40_000))
    }
}
