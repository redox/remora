import MeetingImport
import Storage
import SwiftUI

struct MeetingReader: View {
    let model: MeetingSourcesModel
    let entry: MeetingBrowser.Entry

    private enum Content {
        case recording(LocalMeetingDetail)
        case imported(ImportedMeeting)
    }

    @State private var content: Content?
    @State private var loadedRevision: Int?
    @State private var transcript = false
    @State private var confirmForget = false
    @State private var forgetFailed = false

    var body: some View {
        Group {
            if loadedRevision == model.revision, let content {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(entry.title).font(.largeTitle.bold()).textSelection(.enabled)
                            let date = entry.startedAt.formatted(date: .long, time: .shortened)
                            Group {
                                switch content {
                                case .recording(let recording):
                                    Text("\(entry.source) · \(date)")
                                    Text(engineLabel(recording.engine))
                                case .imported:
                                    Text("Imported from \(entry.source) · \(date)")
                                }
                            }
                            .font(.callout).foregroundStyle(.secondary)
                        }
                        switch content {
                        case .recording(let recording):
                            if recording.summary.interrupted {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Partial transcript").font(.callout.weight(.semibold))
                                        Text(recording.interruptionReason ?? "The interruption reason wasn’t saved for this recording.")
                                    }
                                } icon: {
                                    Image(systemName: "waveform.slash")
                                }
                                .font(.callout).foregroundStyle(.secondary)
                            }
                            Picker("Read", selection: $transcript) {
                                Text("Notes").tag(false)
                                Text("Transcript").tag(true)
                            }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                            if transcript {
                                passage(recording.transcript)
                            } else if let notes = recording.notes {
                                passage(notes)
                            } else {
                                Text(model.generatingNotes.contains(recording.summary.id)
                                     ? "Generating notes on this Mac…" : "On-device notes unavailable.")
                                    .foregroundStyle(.secondary)
                            }
                        case .imported(let meeting):
                            if model.sources.contains(where: { $0.id == meeting.sourceID && $0.provider == .quill }),
                               let id = UUID(uuidString: meeting.remoteID),
                               let url = URL(string: "quill://meeting/\(id.uuidString.lowercased())") {
                                Link("Open in Quill", destination: url)
                            }
                            Divider()
                            passage(meeting.body)
                        }
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(32)
                    .frame(maxWidth: .infinity)
                }
                .toolbar {
                    Menu {
                        Button("Forget…", role: .destructive) { confirmForget = true }
                    } label: {
                        Label("Meeting actions", systemImage: "ellipsis.circle")
                    }
                    .help("Meeting actions")
                }
                .confirmationDialog("Forget this meeting?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget meeting", role: .destructive) {
                        Task {
                            do {
                                switch content {
                                case .recording(let item): try await model.forgetRecording(item.summary.id)
                                case .imported(let item): try model.forget(item)
                                }
                            } catch { forgetFailed = true }
                        }
                    }
                } message: {
                    switch content {
                    case .recording: Text("Remora removes the transcript and notes from this Mac.")
                    case .imported: Text("Remora removes its copy and skips this meeting on future syncs.")
                    }
                }
            } else if loadedRevision == model.revision {
                ContentUnavailableView("Meeting unavailable", systemImage: "text.document")
            } else {
                ProgressView("Loading meeting…")
            }
        }
        .task(id: model.revision) {
            let revision = model.revision
            let result: Content?
            do {
                switch entry.id {
                case .recording(let id):
                    result = try await model.recordings.detail(id: id).map(Content.recording)
                case .imported(let sourceID, let remoteID):
                    result = try await model.browser.importedDetail(sourceID: sourceID, remoteID: remoteID).map(Content.imported)
                }
            } catch { result = nil }
            guard !Task.isCancelled, revision == model.revision else { return }
            content = result
            if case .recording(let item) = result, item.notes == nil { transcript = true }
            loadedRevision = revision
        }
        .alert("Couldn’t forget this meeting", isPresented: $forgetFailed) { Button("OK") {} }
    }

    private func engineLabel(_ engine: MeetingTranscriptionEngine?) -> String {
        switch engine {
        case .openAI(let model): "Transcribed by OpenAI · \(model)"
        case .appleSpeech(let language):
            "Transcribed on this Mac · Apple Speech · \(Locale.current.localizedString(forIdentifier: language) ?? language)"
        case nil: "Transcription engine unknown for this recording"
        }
    }

    private func passage(_ text: String) -> some View {
        Text(text).textSelection(.enabled).lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
