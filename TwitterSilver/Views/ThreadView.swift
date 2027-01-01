import SilverCore
import SwiftUI

struct ThreadView: View {
    private let id: String
    @State private var session: FeedSession

    init(id: String) {
        self.id = id
        _session = State(initialValue: FeedSession(.thread(id: id)))
    }

    var body: some View {
        FeedView(session: session, focus: id) { EmptyView() }
            .navigationTitle("Tweet")
            .navigationBarTitleDisplayMode(.inline)
    }
}
