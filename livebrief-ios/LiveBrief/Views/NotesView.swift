import SwiftUI

struct NotesView: View {
    @ObservedObject var store: LiveBriefStore

    var body: some View {
        List {
            if store.savedBriefs.isEmpty {
                ContentUnavailableView("No Notes", systemImage: "doc.text.magnifyingglass")
            } else {
                ForEach(store.savedBriefs) { brief in
                    NavigationLink {
                        BriefDetailView(brief: brief)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(brief.title)
                                .font(.headline)
                                .lineLimit(2)
                            Text("\(brief.transcript.count) segments")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.deleteBrief(brief)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("Notes")
    }
}

private struct BriefDetailView: View {
    var brief: Brief

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OutputBlock(title: "Summary", systemImage: "list.bullet.rectangle") {
                    Text(brief.summary.isEmpty ? "No summary generated." : brief.summary)
                        .foregroundStyle(brief.summary.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                }

                OutputBlock(title: "Transcript", systemImage: "quote.bubble") {
                    if brief.transcript.isEmpty {
                        Text("No transcript captured.")
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(brief.transcript) { segment in
                                TranscriptRow(segment: segment)
                                if segment.id != brief.transcript.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(brief.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: brief.markdown) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        NotesView(store: LiveBriefStore())
    }
}
