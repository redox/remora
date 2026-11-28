import Dictation
import SwiftUI

struct MeetingRecordingSettingsView: View {
    let env: AppEnvironment
    private var recorder: MeetingRecordingController { env.meetingRecording }
    private var usesOpenAI: Bool { env.dictation.hasTranscriptionKey }

    var body: some View {
        Section("Automatic recording") {
            Toggle(isOn: Binding(get: { recorder.enabled }, set: { enabled in
                recorder.configure(enabled: enabled, locale: recorder.locale)
                if enabled { Task { await prepare() } }
            })) {
                Text("Record meetings automatically")
                Text("Record Google Meet, Zoom, and Teams calls with app audio and your unmuted microphone. Chrome can include audio from other tabs.")
            }
            LabeledContent {
                Text(usesOpenAI ? "OpenAI" : "Apple Speech")
            } label: {
                Text("Transcription")
                if usesOpenAI {
                    Text("Verified audio stays compressed in memory until recording ends. Then it goes to OpenAI using the key in Dictation settings. OpenAI detects the language and bills your API project.")
                } else {
                    Text("Audio is transcribed on this Mac in the selected language.")
                }
            }
            if recorder.enabled {
                if !usesOpenAI { localSpeechSettings }
                if !env.permissions.accessibilityGranted {
                    Button("Allow Accessibility…") { env.permissions.requestAccessibility() }
                }
                if env.permissions.microphone != .granted {
                    Button("Allow microphone…") {
                        if env.permissions.microphone == .notDetermined {
                            Task { await env.permissions.requestMicrophone() }
                        } else {
                            env.permissions.openMicrophoneSettings()
                        }
                    }
                }
                Text(recorder.displayStatus)
            }
        }
        .onAppear { env.dictation.refreshTranscriptionKeyStatus() }
        .task(id: usesOpenAI) {
            guard !usesOpenAI else { return }
            await env.speechAssets.refresh()
        }
    }

    @ViewBuilder
    private var localSpeechSettings: some View {
        Picker("Meeting language", selection: Binding(get: { recorder.locale }, set: {
            recorder.configure(enabled: true, locale: $0)
        })) {
            ForEach(DictationLocale.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .disabled(recorder.busy)
        SpeechModelRow(locale: recorder.locale, state: env.speechAssets.state(recorder.locale)) {
            Task {
                guard recorder.enabled, !usesOpenAI else { return }
                await env.speechAssets.install(recorder.locale)
            }
        }
    }

    private func prepare() async {
        if env.permissions.microphone == .notDetermined { await env.permissions.requestMicrophone() }
        guard recorder.enabled else { return }
        if !usesOpenAI {
            await env.speechAssets.refresh()
            if recorder.enabled, !usesOpenAI { await env.speechAssets.install(recorder.locale) }
        }
        recorder.check()
    }
}
