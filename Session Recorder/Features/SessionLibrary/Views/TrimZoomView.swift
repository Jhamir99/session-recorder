import SwiftUI

/// Fine adjustment of one trim edge (RF-5): the 30 seconds around it, moved by dragging anywhere on the
/// zoomed waveform or with the buttons, and a button to listen to it.
struct TrimZoomView: View {
    let waveform: WaveformData?
    /// Part of the session shown, in seconds.
    let window: ClosedRange<TimeInterval>
    let range: TrimRange
    let edge: TrimEdge
    let progress: PlaybackProgress
    let canPlay: Bool
    let onDrag: (TimeInterval) -> Void
    let onDragEnd: () -> Void
    let onNudge: (TimeInterval) -> Void
    let onListen: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 0
    /// Time of the edge when the drag began: the edge moves with the finger from where it was, so it is
    /// never hidden under it.
    @State private var dragStartTime: TimeInterval?
    /// Also resets when the system cancels the drag (e.g. an alert appears), unlike `onEnded`.
    @GestureState private var isDragging = false

    private let handleWidth: CGFloat = 12

    private var length: TimeInterval { window.upperBound - window.lowerBound }

    var body: some View {
        VStack(spacing: 8) {
            zoomedWaveform
                .frame(height: 80)
            HStack {
                Text(SessionLibraryLogic.formatPlaybackTime(window.lowerBound))
                Spacer()
                Text(SessionLibraryLogic.formatPlaybackTime(window.upperBound))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    // Two per row: in one row, large labels would be cut.
                    HStack(spacing: 8) {
                        nudgeButton(-1)
                        nudgeButton(1)
                    }
                    HStack(spacing: 8) {
                        nudgeButton(-0.1)
                        nudgeButton(0.1)
                    }
                    listenButton
                } else {
                    HStack(spacing: 8) {
                        nudgeButton(-1)
                        nudgeButton(-0.1)
                        listenButton
                        nudgeButton(0.1)
                        nudgeButton(1)
                    }
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private var listenButton: some View {
        Button(edge == .start
               ? String(localized: "Listen to the start", comment: "Trim: plays from the start of the selection")
               : String(localized: "Listen to the end", comment: "Trim: plays the last seconds of the selection"),
               systemImage: "speaker.wave.2.fill", action: onListen)
            .labelStyle(.iconOnly)
            .disabled(!canPlay)
    }

    private var zoomedWaveform: some View {
        WaveformCanvas(waveform: waveform, visible: window)
            .overlay {
                GeometryReader { geometry in
                    let startX = xPosition(range.start, width: geometry.size.width)
                    let endX = xPosition(range.end, width: geometry.size.width)
                    ZStack(alignment: .leading) {
                        TrimDimming(startX: startX, endX: endX, width: geometry.size.width)
                        TrimHandle()
                            .frame(width: handleWidth)
                            .offset(x: (edge == .start ? startX : endX) - handleWidth / 2)
                    }
                }
            }
            .overlay { Playhead(progress: progress, visible: window) }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            // High priority: adjusting must not scroll the detail.
            .highPriorityGesture(dragGesture)
            .onChange(of: isDragging) { _, dragging in
                guard !dragging else { return }
                dragStartTime = nil
                onDragEnd()
            }
            // VoiceOver uses the handles of the whole waveform and the buttons below.
            .accessibilityHidden(true)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                guard width > 0 else { return }
                let start = dragStartTime ?? range.time(of: edge)
                dragStartTime = start
                let time = start + value.translation.width / width * length
                onDrag(min(max(time, window.lowerBound), window.upperBound))
            }
    }

    private func xPosition(_ time: TimeInterval, width: CGFloat) -> CGFloat {
        SessionLibraryLogic.xPosition(time: time - window.lowerBound, duration: length, width: width)
    }

    private func nudgeButton(_ seconds: TimeInterval) -> some View {
        let amount = abs(seconds)
        let spoken = Measurement(value: amount, unit: UnitDuration.seconds)
            .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number))
        return Button {
            onNudge(seconds)
        } label: {
            Text(verbatim: "\(seconds < 0 ? "\u{2212}" : "+")\(amount.formatted()) s")
                .font(.footnote.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(seconds < 0
            ? String(localized: "Move back \(spoken)", comment: "VoiceOver: trim button; the value is a time such as 1 second")
            : String(localized: "Move forward \(spoken)", comment: "VoiceOver: trim button; the value is a time such as 1 second"))
    }
}

#Preview("Trim zoom") {
    TrimZoomView(
        waveform: SessionDetailViewModel.previewWaveform(seconds: 120), window: 30...60, range: TrimRange(start: 41.2, end: 110),
        edge: .start, progress: PlaybackProgress(), canPlay: true, onDrag: { _ in }, onDragEnd: {}, onNudge: { _ in }, onListen: {}
    )
    .padding()
}
