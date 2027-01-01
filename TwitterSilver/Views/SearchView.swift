import SilverCore
import SwiftUI

struct SearchView: View {
    @State private var text = ""
    @State private var query = ""

    var body: some View {
        Group {
            if query.isEmpty {
                Notice(title: "Search Twitter", message: "Find Tweets by word, #hashtag or from:someone.") { Bird(size: 56) }
            } else {
                SearchResults(query: query).id(query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, prompt: "Search Twitter")
        .textInputAutocapitalization(.never)
        .onSubmit(of: .search) { query = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        .onChange(of: text) { text in if text.isEmpty { query = "" } }
    }
}

struct SearchResults: View {
    @State private var tab = FeedSource.SearchTab.top
    @StateObject private var top: FeedSession
    @StateObject private var latest: FeedSession

    init(query: String) {
        _top = StateObject(wrappedValue: FeedSession(.search(query, .top)))
        _latest = StateObject(wrappedValue: FeedSession(.search(query, .latest)))
    }

    var body: some View {
        FeedView(session: tab == .top ? top : latest) {
            Picker("Sort", selection: $tab) {
                Text("Top").tag(FeedSource.SearchTab.top)
                Text("Latest").tag(FeedSource.SearchTab.latest)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .id(tab)
        .navigationBarTitleDisplayMode(.inline)
    }
}
