import SilverCore
import SwiftUI

struct SearchView: View {
    @State private var text = ""
    @State private var query = ""
    @StateObject private var explore = FeedSession(.explore)

    var body: some View {
        Group {
            if query.isEmpty {
                FeedView(session: explore) {
                    Text("Trends for you")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            } else {
                SearchResults(query: query).id(query)
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Twitter")
        .textInputAutocapitalization(.never)
        .onSubmit(of: .search) { query = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        .onChange(of: text) { text in if text.isEmpty { query = "" } }
    }
}

struct SearchResults: View {
    @State private var tab = FeedSource.SearchTab.top
    @StateObject private var top: FeedSession
    @StateObject private var latest: FeedSession
    @StateObject private var people: FeedSession
    @StateObject private var media: FeedSession

    init(query: String) {
        _top = StateObject(wrappedValue: FeedSession(.search(query, .top)))
        _latest = StateObject(wrappedValue: FeedSession(.search(query, .latest)))
        _people = StateObject(wrappedValue: FeedSession(.search(query, .people)))
        _media = StateObject(wrappedValue: FeedSession(.search(query, .media)))
    }

    var body: some View {
        FeedView(session: session) {
            Picker("Show", selection: $tab) {
                Text("Top").tag(FeedSource.SearchTab.top)
                Text("Latest").tag(FeedSource.SearchTab.latest)
                Text("People").tag(FeedSource.SearchTab.people)
                Text("Media").tag(FeedSource.SearchTab.media)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .id(tab)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var session: FeedSession {
        switch tab {
        case .top: top
        case .latest: latest
        case .people: people
        case .media: media
        }
    }
}
