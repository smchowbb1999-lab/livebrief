import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: LiveBriefStore

    var body: some View {
        Form {
            Section("API Keys") {
                SecureField("Google AI Studio key", text: $store.geminiAPIKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("DeepSeek key", text: $store.deepSeekAPIKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button {
                    store.saveAPIKeys()
                } label: {
                    Label("Save Keys", systemImage: "key.fill")
                }
            }

            Section("Transcription") {
                TextField("Gemini model", text: $store.settings.transcriptModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Picker("Output", selection: $store.settings.outputLanguage) {
                    ForEach(OutputLanguage.allCases) { language in
                        Text(language.title).tag(language)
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
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Stepper("Summarize every \(store.settings.summaryEvery) chunks", value: $store.settings.summaryEvery, in: 1...8)
            }

            Section("Capture") {
                Stepper("Chunk length \(store.settings.chunkSeconds)s", value: $store.settings.chunkSeconds, in: 10...90, step: 5)
            }
        }
        .navigationTitle("Settings")
    }
}

#Preview {
    NavigationStack {
        SettingsView(store: LiveBriefStore())
    }
}
