import SwiftUI

/// Trim mode controls (RF-5): exact start/end/duration and playing the selection. Start and End open the
/// zoomed waveform (`zoom`) to adjust them. Cancel and Save are in the navigation bar while trimming.
struct TrimControlsView<Zoom: View>: View {
    let range: TrimRange
    /// Edge open in `zoom`; choosing it again closes it.
    let selectedEdge: TrimEdge?
    let canPlay: Bool
    let isPlaying: Bool
    let onSelectEdge: (TrimEdge?) -> Void
    let onPlaySelection: () -> Void
    @ViewBuilder let zoom: Zoom
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 12) {
            if dynamicTypeSize.isAccessibilitySize {
                // One per row: side by side, large times would be cut.
                VStack(spacing: 8) {
                    edgeButton("Start", edge: .start, alignment: .center)
                    edgeButton("End", edge: .end, alignment: .center)
                    timeColumn("Duration", SessionLibraryLogic.formatTrimTime(range.duration), alignment: .center)
                }
            } else {
                HStack {
                    edgeButton("Start", edge: .start, alignment: .leading)
                    Spacer()
                    timeColumn("Duration", SessionLibraryLogic.formatTrimTime(range.duration), alignment: .center)
                    Spacer()
                    edgeButton("End", edge: .end, alignment: .trailing)
                }
            }

            zoom

            Button(isPlaying ? String(localized: "Pause", comment: "Trim") : String(localized: "Play Selection", comment: "Trim"),
                   systemImage: isPlaying ? "pause.circle.fill" : "play.circle.fill",
                   action: onPlaySelection)
                .labelStyle(.iconOnly)
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .buttonStyle(.plain)
                .disabled(!canPlay)

            // With End open, only the last seconds are played.
            if selectedEdge == .end, range.duration > SessionLibraryLogic.trimEndPreviewSeconds {
                Text("Plays the last \(Int(SessionLibraryLogic.trimEndPreviewSeconds)) seconds.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if range.duration < SessionLibraryLogic.minimumTrimDuration {
                Text("The selection must be at least 1 second long.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else {
                Text("Save creates a new session. The original is kept.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func edgeButton(_ title: LocalizedStringKey, edge: TrimEdge, alignment: HorizontalAlignment) -> some View {
        let isSelected = selectedEdge == edge
        return Button {
            onSelectEdge(isSelected ? nil : edge)
        } label: {
            timeColumn(title, SessionLibraryLogic.formatTrimTime(range.time(of: edge)), alignment: alignment)
                .foregroundStyle(.tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.tint.opacity(isSelected ? 0.2 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows this part of the waveform enlarged.")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func timeColumn(_ title: LocalizedStringKey, _ value: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.monospacedDigit())
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Trim") {
    TrimControlsView(range: TrimRange(start: 12.3, end: 3605.7), selectedEdge: .start, canPlay: true, isPlaying: false,
                     onSelectEdge: { _ in }, onPlaySelection: {}) { EmptyView() }
        .padding()
}
