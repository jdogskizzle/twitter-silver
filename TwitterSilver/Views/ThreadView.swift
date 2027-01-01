import SilverCore
import SwiftUI

struct ThreadView: View {
    private let id: String
    @StateObject private var session: FeedSession
    /// The tweet as the last screen had it, shown while the replies load.
    @State private var known: FeedItem?

    init(id: String) {
        self.id = id
        _known = State(initialValue: SeenTweets.shared.row(id))
        _session = StateObject(wrappedValue: FeedSession(.thread(id: id)))
    }

    var body: some View {
        FeedView(session: session, focus: id, known: known) { EmptyView() }
            .navigationTitle("Tweet")
            .navigationBarTitleDisplayMode(.inline)
    }
}
