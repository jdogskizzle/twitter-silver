import Foundation
import SilverCore

/// Where accounts are based. Asks the site about one visible account at a time and remembers the answer.
@MainActor
final class CountryBook {
    static let shared = CountryBook()
    static let setting = "showsFlags"

    private struct Entry: Codable {
        let country: Country?
        let date: Date
    }

    private let lifetime: TimeInterval = 30 * 86400
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("countries.json")
    private var entries: [String: Entry] = [:]
    private var failed: Set<String> = []
    private var isAsking = false
    private var pausedUntil = Date.distantPast

    private init() {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        entries = saved.filter { $0.value.date > Date() - lifetime }
    }

    func knows(_ handle: String) -> Bool { entries[handle.lowercased()] != nil }

    /// The accounts known to be based in any of these places.
    func handles(in places: Set<String>) -> Set<String> {
        Set(entries.filter { $0.value.country.map { places.contains($0.id) } == true }.keys)
    }

    /// Finds out about a whole feed's accounts ahead of their being shown, waiting out Twitter's limit if need be.
    func lookUp(_ handles: [String]) async {
        for handle in handles where !knows(handle) {
            while !Task.isCancelled, pausedUntil > Date() { await pause(5) }
            if Task.isCancelled { return }
            _ = await country(of: handle)
        }
    }

    func known(_ handle: String) -> Country? { entries[handle.lowercased()]?.country }

    /// Waits for its turn. Stops waiting when the row that wanted it leaves the screen.
    func country(of handle: String) async -> Country? {
        #if DEBUG
        if Demo.isOn { return Demo.country(of: handle) }
        #endif
        let key = handle.lowercased()
        // Lets rows that are only scrolling past go without a question.
        if entries[key] == nil { await pause(0.6) }
        while !Task.isCancelled {
            if let entry = entries[key] { return entry.country }
            if failed.contains(key) || Date() < pausedUntil { return nil }
            if !isAsking, let page = HiddenPagePool.shared.anyWarm {
                isAsking = true
                // Goes on even if the row leaves, so that the answer isn't wasted.
                await Task { await ask(key, handle, page) }.value
                isAsking = false
            } else {
                await pause(0.4)
            }
        }
        return nil
    }

    func forget() {
        entries = [:]
        failed = []
        try? FileManager.default.removeItem(at: file)
    }

    private func ask(_ key: String, _ handle: String, _ page: HiddenPage) async {
        guard let answer = await page.about(handle) else { return await pause(2) }
        if answer.status == 429 {
            pausedUntil = answer.reset.map { Date(timeIntervalSince1970: $0) } ?? Date() + 900
            return
        }
        do throws(ResponseError) {
            guard answer.status == 200 else { throw .unreadable }
            let country = try Country.parse(answer.body, handle: handle)
            entries[key] = Entry(country: country, date: Date())
            RegionFilter.shared.learned(country, of: key)
            save()
        } catch {
            failed.insert(key)
        }
        await pause(1.5)
    }

    private func save() {
        let (entries, file) = (entries, file)
        Task.detached(priority: .utility) {
            try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
