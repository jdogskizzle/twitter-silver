import Combine
import SilverCore
import WebKit

/// The accounts on this device and the one in use. Each has a browser store of its own, which holds
/// its login, so the app never handles passwords or session cookies itself.
@MainActor
final class Account: NSObject, ObservableObject {
    static let shared = Account()

    enum State { case checking, loggedOut, loggedIn }

    struct Slot: Codable, Identifiable, Equatable {
        let id: UUID
        /// The first account lives in the app's default store, the only one before iOS 17.
        let usesDefaultStore: Bool
        var handle: String?
    }

    @Published private(set) var state = State.checking
    @Published private(set) var slots: [Slot]
    @Published private(set) var currentID: UUID
    /// Kept because a store stops reporting changes once it's let go.
    private var stores: [UUID: WKWebsiteDataStore] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: "accounts").flatMap { try? JSONDecoder().decode([Slot].self, from: $0) } ?? []
        let slots = saved.isEmpty
            ? [Slot(id: UUID(), usesDefaultStore: true, handle: defaults.string(forKey: "handle"))] : saved
        self.slots = slots
        let current = defaults.string(forKey: "account").flatMap(UUID.init)
        currentID = slots.first { $0.id == current }?.id ?? slots[0].id
        super.init()
        save()
    }

    static var canAdd: Bool {
        if #available(iOS 17, *) { return true }
        return false
    }

    var handle: String? { slots.first { $0.id == currentID }?.handle }

    var store: WKWebsiteDataStore { store(of: slots.first { $0.id == currentID }!) }

    func note(handle: String) {
        guard let index = slots.firstIndex(where: { $0.id == currentID }), slots[index].handle != handle else { return }
        slots[index].handle = handle
        save()
    }

    func start() async { await check() }

    func check() async {
        let id = currentID
        let store = store
        let cookies = await store.httpCookieStore.allCookies()
        guard id == currentID else { return }
        let hasSession = cookies.contains { $0.name == "auth_token" && Site.isSite($0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain) }
        let new: State = hasSession ? .loggedIn : .loggedOut
        if state != new { state = new }
    }

    func use(_ id: UUID) async {
        guard id != currentID, slots.contains(where: { $0.id == id }) else { return }
        leave()
        currentID = id
        save()
        await check()
    }

    /// Makes room for another account and moves to it. The person then logs in there.
    func add() async {
        guard Self.canAdd else { return }
        let slot = Slot(id: UUID(), usesDefaultStore: false, handle: nil)
        slots.append(slot)
        await use(slot.id)
    }

    /// Logs out the account in use, and moves to another if there is one.
    func logOut() async {
        let (slot, store) = (slots.first { $0.id == currentID }!, store)
        leave()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        slots.removeAll { $0.id == slot.id }
        stores[slot.id] = nil
        ReadTweets.shared.forget(slot.id)
        if slots.isEmpty {
            slots = [Slot(id: UUID(), usesDefaultStore: true, handle: nil)]
            CountryBook.shared.forget()
        }
        currentID = slots[0].id
        save()
        await check()
    }

    /// Puts away everything that belongs to the account in use.
    private func leave() {
        state = .checking
        HiddenPagePool.shared.removeAll()
        Interactions.shared.forget()
        SeenTweets.shared.forget()
        Badges.shared.update((0, 0))
    }

    private func store(of slot: Slot) -> WKWebsiteDataStore {
        if let store = stores[slot.id] { return store }
        var store = WKWebsiteDataStore.default()
        if #available(iOS 17, *), !slot.usesDefaultStore { store = WKWebsiteDataStore(forIdentifier: slot.id) }
        store.httpCookieStore.add(self)
        stores[slot.id] = store
        return store
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(slots), forKey: "accounts")
        defaults.set(currentID.uuidString, forKey: "account")
    }
}

extension Account: WKHTTPCookieStoreObserver {
    nonisolated func cookiesDidChange(in store: WKHTTPCookieStore) {
        Task { @MainActor in await check() }
    }
}
