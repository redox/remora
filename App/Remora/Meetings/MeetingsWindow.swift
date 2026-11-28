import MeetingImport
import SwiftUI

struct MeetingsWindow: View {
    static let id = "meetings"
    let env: AppEnvironment
    private var model: MeetingSourcesModel { env.meetingSources }
    @State private var query = ""
    @State private var scope = MeetingBrowser.Scope.all
    @State private var selection: MeetingBrowser.Entry.ID?
    @State private var entries: [MeetingBrowser.Entry] = []
    @State private var next: MeetingBrowser.Cursor?
    @State private var loadedSearch: Search?
    @State private var failed = false
    @State private var loadingMore = false
    @State private var retry = 0

    private struct Search: Equatable {
        let query: String
        let scope: MeetingBrowser.Scope
        let revision: Int
        let deleting: Bool
        let retry: Int
    }

    private var search: Search {
        Search(query: query, scope: scope, revision: model.revision, deleting: env.isDeletingAll, retry: retry)
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                Picker("Meeting type", selection: $scope) {
                    Text("All").tag(MeetingBrowser.Scope.all)
                    Text("Recorded").tag(MeetingBrowser.Scope.recorded)
                    Text("Imported").tag(MeetingBrowser.Scope.imported)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12).padding(.vertical, 8)
                List(selection: $selection) {
                    if loadedSearch == search {
                        let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.startedAt) }
                        ForEach(days.keys.sorted(by: >), id: \.self) { day in
                            Section(dayTitle(day)) {
                                ForEach(days[day] ?? []) { meeting in
                                    MeetingListRow(meeting: meeting).tag(meeting.id)
                                }
                            }
                        }
                        if next != nil {
                            if loadingMore { ProgressView().controlSize(.small) }
                            else {
                                Button(failed ? "Retry loading more" : "Load more meetings") { loadingMore = true }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .searchable(text: $query, placement: .sidebar, prompt: "Search meetings")
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 295, max: 420)
            .navigationTitle("Meetings")
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbar {
                    Button { env.openSettings(tab: .meetingSources) } label: {
                        Label("Meeting settings", systemImage: "slider.horizontal.3")
                    }
                    .help("Meeting settings")
                }
        }
        .frame(minWidth: 680, minHeight: 420)
        .task(id: search) { await refresh(search) }
        .task(id: loadingMore) {
            if loadingMore, let next { await load(search, after: next, limit: 50) }
        }
    }

    @ViewBuilder private var detail: some View {
        if loadedSearch != search {
            ProgressView("Loading meetings…")
        } else if let entry = entries.first(where: { $0.id == selection }) {
            MeetingReader(model: model, entry: entry).id(entry.id)
        } else if failed {
            ContentUnavailableView {
                Label("Couldn’t load meetings", systemImage: "exclamationmark.circle")
            } actions: {
                Button("Try again") { retry += 1 }
            }
        } else if entries.isEmpty, !query.isEmpty {
            ContentUnavailableView.search(text: query)
        } else if entries.isEmpty {
            ContentUnavailableView {
                Label(scope == .all ? "No meetings yet" : scope == .recorded ? "No recordings yet" : "No imported meetings yet",
                      systemImage: "person.2")
            } description: {
                Text(scope == .recorded ? "Turn on automatic recording to keep a transcript of your calls." :
                     scope == .imported ? "Connect a meeting source to bring in your notes." :
                        "Record a call or connect a source to see your meetings here.")
            } actions: {
                Button("Meeting settings…") { env.openSettings(tab: .meetingSources) }
            }
        } else {
            ContentUnavailableView("Select a meeting", systemImage: "text.document")
        }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    private func refresh(_ request: Search) async {
        let sameFilter = loadedSearch?.query == request.query && loadedSearch?.scope == request.scope
        let limit = sameFilter ? max(50, entries.count) : 50
        loadingMore = false
        guard !request.deleting else { return }
        if !request.query.isEmpty, !sameFilter {
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
        }
        await load(request, after: nil, limit: limit)
    }

    private func load(_ request: Search, after cursor: MeetingBrowser.Cursor?, limit: Int) async {
        do {
            let page = try await model.browser.page(request.query, scope: request.scope, after: cursor, limit: limit)
            guard !Task.isCancelled, request == search else { return }
            if cursor == nil { entries = page.entries } else { entries.append(contentsOf: page.entries) }
            next = page.next
            if !entries.contains(where: { $0.id == selection }) { selection = entries.first?.id }
            failed = false
        } catch {
            guard !Task.isCancelled, request == search else { return }
            if cursor == nil {
                entries = []
                next = nil
                selection = nil
            }
            failed = true
        }
        loadedSearch = request
        loadingMore = false
    }
}

private struct MeetingListRow: View {
    let meeting: MeetingBrowser.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(meeting.title).font(.headline).lineLimit(2)
            HStack {
                Label(meeting.source, systemImage: icon)
                    .lineLimit(1)
                Spacer()
                Text(meeting.startedAt, format: .dateTime.hour().minute())
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch meeting.id {
        case .recording: "waveform"
        case .imported: "square.and.arrow.down"
        }
    }
}
