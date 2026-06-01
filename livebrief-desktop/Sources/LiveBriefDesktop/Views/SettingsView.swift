import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: LiveBriefDesktopStore

    var body: some View {
        Form {
            Section("API Keys") {
                SecureField("Google AI Studio key", text: $store.geminiAPIKey)
                    .textFieldStyle(.roundedBorder)

                SecureField("DeepSeek key", text: $store.deepSeekAPIKey)
                    .textFieldStyle(.roundedBorder)

                Button {
                    store.saveAPIKeys()
                } label: {
                    Label("Save Keys", systemImage: "key.fill")
                }
            }

            Section("Transcription") {
                TextField("Gemini model", text: $store.settings.transcriptModel)
                    .textFieldStyle(.roundedBorder)
                Picker("Output language", selection: $store.settings.outputLanguage) {
                    ForEach(OutputLanguage.allCases) { language in
                        Text(language.rawValue).tag(language)
                    }
                }
            }

            Section("Summary") {
                Picker("Provider", selection: $store.settings.summaryProvider) {
                    ForEach(SummaryProvider.allCases) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
                .onChange(of: store.settings.summaryProvider) { _, newProvider in
                    store.settings.summaryModel = newProvider.defaultModel
                }

                TextField("Summary model", text: $store.settings.summaryModel)
                    .textFieldStyle(.roundedBorder)
                Stepper("Summarize every \(store.settings.summaryEvery) chunks", value: $store.settings.summaryEvery, in: 1...8)
            }

            Section("Capture") {
                Picker("Default mode", selection: $store.settings.captureMode) {
                    ForEach(CaptureMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Stepper("Chunk length \(store.settings.chunkSeconds)s", value: $store.settings.chunkSeconds, in: 10...90, step: 5)
                Toggle("Save recordings to Music/LiveBrief Recordings", isOn: $store.settings.saveRecordings)
            }
        }
        .formStyle(.grouped)
        .padding(24)
        .navigationTitle("Settings")
    }
}
