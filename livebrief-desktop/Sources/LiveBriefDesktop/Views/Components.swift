import SwiftUI

struct StatusBadge: View {
    var state: CaptureState

    var body: some View {
        Text(state.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.13), in: Capsule())
    }

    private var tint: Color {
        switch state {
        case .recording:
            return .green
        case .processing:
            return .orange
        case .needsKey, .needsPermission, .error:
            return .red
        case .idle, .stopped:
            return .secondary
        }
    }
}

struct MetricTile: View {
    var title: String
    var value: String
    var systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct OutputPanel<Content: View>: View {
    var title: String
    var systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct TranscriptRow: View {
    var segment: TranscriptSegment

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(segment.timeLabel) - \(segment.source.label) chunk \(segment.number)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(segment.text)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}
