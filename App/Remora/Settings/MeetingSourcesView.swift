import MeetingImport
import Storage
import SwiftUI

struct MeetingSourcesView: View {
    let env: AppEnvironment
    private var model: MeetingSourcesModel { env.meetingSources }
    @Environment(\.openWindow) private var openWindow
    @State private var addingSource = false
    @State private var syncingSource: MeetingSource?
    @State private var disconnecting: MeetingSource?
    @State private var confirmChatAccess = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Open Meetings") { openWindow(id: MeetingsWindow.id) }
                } label: {
                    Label("Meeting library", systemImage: "books.vertical")
                    Text("Recordings and imported notes")
                }
            }
            MeetingRecordingSettingsView(env: env)
            Section("Connected sources") {
                ForEach(model.sources) { source in
                    LabeledContent {
                        Menu {
                            Button("Sync…") { syncingSource = source }
                                .disabled(model.syncing.contains(source.id))
                            Button("Disconnect…", role: .destructive) { disconnecting = source }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Manage \(source.provider.title)")
                    } label: {
                        Text(source.provider.title)
                        if source.provider != .granola { Text(source.endpoint).lineLimit(1) }
                        if model.syncing.contains(source.id) { Text("Syncing…") }
                        else if let status = model.statuses[source.id] { Text(status) }
                    }
                }
                Button { addingSource = true } label: {
                    Label("Add source…", systemImage: "plus")
                }
                .disabled(model.connecting)
                if model.connecting { ProgressView("Connecting…").controlSize(.small) }
            }
            Section("Access to meetings") {
                Toggle(isOn: recordingAccess(.chat)) {
                    Text("Use recordings in chat")
                    Text("Remora chat can send matching transcript and notes excerpts to OpenAI.")
                }
                Toggle(isOn: recordingAccess(.mcp)) {
                    Text("Share recordings with MCP clients")
                    Text("Connected clients can read matching transcript and notes excerpts.")
                }
                if !model.sources.isEmpty {
                    Toggle(isOn: Binding(get: { model.chatAccessEnabled }, set: { enabled in
                        if enabled { confirmChatAccess = true } else { model.setChatAccess(false) }
                    })) {
                        Text("Let Remora chat search imported meetings")
                        Text("Relevant excerpts can be sent to OpenAI through your ChatGPT account.")
                    }
                }
            }
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $addingSource) { AddMeetingSourceView(model: model) }
        .sheet(item: $syncingSource) { source in
            MeetingSyncSheet(source: source, model: model)
        }
        .alert("Allow chat to use imported meetings?", isPresented: $confirmChatAccess) {
            Button("Allow") { model.setChatAccess(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Relevant meeting excerpts may be sent to OpenAI through your ChatGPT account.")
        }
        .confirmationDialog("Disconnect this source?", isPresented: Binding(
            get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
                            titleVisibility: .visible, presenting: disconnecting) { source in
            Button("Disconnect and remove imports", role: .destructive) {
                Task { await model.disconnect(source) }
            }
        } message: { _ in
            Text("Remora removes the imported meetings from this source.")
        }
    }

    private func recordingAccess(_ scope: RecordingSearchAccess) -> Binding<Bool> {
        Binding(get: { model.recordingAccess.contains(scope) },
                set: { model.setRecordingAccess(scope, enabled: $0) })
    }
}

private struct AddMeetingSourceView: View {
    let model: MeetingSourcesModel
    @Environment(\.dismiss) private var dismiss
    @State private var provider: MeetingSource.Provider = .quill
    @State private var endpoint = ""
    @State private var invalidURL = false
    @State private var since = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Add a meeting source").font(.title2.bold())
            Picker("Provider", selection: $provider) {
                ForEach(MeetingSource.Provider.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if provider == .granola {
                Text("Sign in to import notes from your Granola workspace.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Local MCP URL").font(.headline)
                    TextField("Local MCP URL", text: $endpoint, prompt: Text("http://127.0.0.1:8080/mcp"))
                        .labelsHidden().textFieldStyle(.roundedBorder)
                        .onChange(of: endpoint) { invalidURL = false }
                    if invalidURL {
                        Text("Enter a local HTTP URL with a port, such as http://127.0.0.1:8080/mcp.")
                            .font(.callout).foregroundStyle(.red)
                    }
                    Text(provider == .quill
                         ? "Copy the local HTTP URL from Quill Settings › MCP Server."
                         : "Use a local Streamable HTTP server that provides meeting notes or transcripts.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            DatePicker("Import meetings since", selection: $since, in: ...Date.now, displayedComponents: .date)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(provider == .granola ? "Sign in to Granola" : "Connect") {
                    let address = provider == .granola ? MeetingEndpoint.granola : endpoint
                    guard (try? MeetingEndpoint(provider, address)) != nil else {
                        invalidURL = true
                        return
                    }
                    model.connect(provider: provider, endpoint: address,
                                  since: Calendar.current.startOfDay(for: since))
                    dismiss()
                }
                .disabled(provider != .granola && endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 430)
    }
}

private struct MeetingSyncSheet: View {
    let source: MeetingSource
    let model: MeetingSourcesModel
    @Environment(\.dismiss) private var dismiss
    @State private var since = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Sync \(source.provider.title)").font(.title2.bold())
            DatePicker("Import meetings since", selection: $since, in: ...Date.now, displayedComponents: .date)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sync") {
                    model.syncNow(source, since: Calendar.current.startOfDay(for: since))
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 360)
    }
}
