import SwiftUI

extension EnvironmentValues {
    /// Bars or a filled line (settings RF-14); set by ContentView from Settings.
    @Entry var waveformStyle: WaveformStyle = .bars
}

/// Whole-session waveform (RF-2): bars mirrored around the center, drawn for the full duration so a
/// partial waveform fills left to right. With `progress`, shows the playhead; with `onSeek`, tapping or
/// dragging moves it. With `trimRange`, shows the trim handles.
struct WaveformView: View {
    let waveform: WaveformData?
    /// Session duration (the waveform may still be shorter while it is computed).
    let duration: TimeInterval
    var isLoading = false
    var progress: PlaybackProgress?
    var onSeek: ((TimeInterval) -> Void)?
    /// Trim mode (RF-5): handles at the range edges; outside the range is dimmed.
    var trimRange: TrimRange?
    var onTrim: ((TrimEdge, TimeInterval) -> Void)?
    /// Gray instead of the accent color: only a reference while a part is shown enlarged.
    var isMuted = false

    @State private var width: CGFloat = 0

    var body: some View {
        WaveformCanvas(waveform: waveform, visible: 0...max(duration, 0), color: isMuted ? .gray : .accentColor)
            .overlay {
                if waveform == nil && isLoading {
                    ProgressView()
                }
            }
            .overlay {
                if let progress {
                    Playhead(progress: progress, visible: 0...max(duration, 0))
                }
            }
            .accessibilityHidden(true)
            .overlay {
                WaveformAccessibility(progress: progress ?? PlaybackProgress(), duration: duration, isLoading: isLoading, onSeek: onSeek)
            }
            .overlay {
                if let trimRange {
                    TrimOverlay(range: trimRange, duration: duration) { onTrim?($0, $1) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(Rectangle())
            .gesture(seekGesture, isEnabled: onSeek != nil)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Tap or drag anywhere on the waveform to move the playback position.
    private var seekGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in seek(atX: value.location.x) }
    }

    private func seek(atX x: CGFloat) {
        guard width > 0 else { return }
        onSeek?(SessionLibraryLogic.time(xPosition: x, width: width, duration: duration))
    }
}

/// VoiceOver element for the whole waveform (NFR-1): the playback position, moved 15 seconds by swiping up
/// or down. Observes the position by itself so the waveform is not redrawn while playing.
private struct WaveformAccessibility: View {
    @ObservedObject var progress: PlaybackProgress
    let duration: TimeInterval
    let isLoading: Bool
    let onSeek: ((TimeInterval) -> Void)?

    var body: some View {
        let element = Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Waveform")
        if let onSeek {
            element
                .accessibilityValue(String(localized: "\(SessionLibraryLogic.formatPlaybackTime(progress.time)) of \(SessionLibraryLogic.formatPlaybackTime(duration))", comment: "VoiceOver: playback position of total duration"))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: onSeek(progress.time + SessionLibraryLogic.skipInterval)
                    case .decrement: onSeek(progress.time - SessionLibraryLogic.skipInterval)
                    @unknown default: break
                    }
                }
        } else {
            element
                .accessibilityValue(isLoading
                    ? String(localized: "Loading", comment: "VoiceOver: waveform")
                    : String(localized: "\(SessionLibraryLogic.formatPlaybackTime(duration)) long", comment: "VoiceOver: waveform duration"))
        }
    }
}

/// Draws the `visible` part (seconds) of a waveform in the style chosen in Settings.
struct WaveformCanvas: View {
    let waveform: WaveformData?
    let visible: ClosedRange<TimeInterval>
    var color = Color.accentColor
    @Environment(\.waveformStyle) private var style

    private let barWidth: CGFloat = 2
    private let barSpacing: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let length = visible.upperBound - visible.lowerBound
            guard let waveform, length > 0 else { return }
            let barCount = max(Int(size.width / (barWidth + barSpacing)), 1)
            let bars = SessionLibraryLogic.waveformBars(waveform, visible: visible, barCount: barCount)
            let loadedPart = min(max((waveform.duration - visible.lowerBound) / length, 0), 1)
            let loadedBars = Int((loadedPart * Double(barCount)).rounded(.down))
            let midY = size.height / 2
            let step = barWidth + barSpacing
            let loaded = Array(bars.prefix(loadedBars))
            switch style {
            case .bars:
                for (index, value) in loaded.enumerated() {
                    // Linear peak scale (like most audio editors), so loud and quiet parts differ clearly.
                    let height = max(CGFloat(value) * size.height, 1)
                    let x = CGFloat(index) * step
                    let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                }
            case .line:
                // Filled outline: the top edge left to right, then the mirrored bottom edge back.
                guard loaded.count > 1 else { return }
                var path = Path()
                for (index, value) in loaded.enumerated() {
                    let point = CGPoint(x: CGFloat(index) * step + barWidth / 2, y: midY - max(CGFloat(value) * size.height, 1) / 2)
                    index == 0 ? path.move(to: point) : path.addLine(to: point)
                }
                for (index, value) in loaded.enumerated().reversed() {
                    path.addLine(to: CGPoint(x: CGFloat(index) * step + barWidth / 2, y: midY + max(CGFloat(value) * size.height, 1) / 2))
                }
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(0.85)))
            }
        }
    }
}

/// Dims the parts outside the range and shows a draggable handle at each edge (RF-5).
private struct TrimOverlay: View {
    let range: TrimRange
    let duration: TimeInterval
    let onChange: (TrimEdge, TimeInterval) -> Void

    private let handleWidth: CGFloat = 12

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let startX = SessionLibraryLogic.xPosition(time: range.start, duration: duration, width: width)
            let endX = SessionLibraryLogic.xPosition(time: range.end, duration: duration, width: width)
            ZStack(alignment: .leading) {
                TrimDimming(startX: startX, endX: endX, width: width)
                Rectangle()
                    .strokeBorder(.yellow, lineWidth: 2)
                    .frame(width: max(endX - startX, 2))
                    .offset(x: startX)
                    .allowsHitTesting(false)
                handle(.start, atX: startX, width: width)
                handle(.end, atX: endX, width: width)
            }
        }
        .coordinateSpace(name: Self.space)
    }

    private func handle(_ edge: TrimEdge, atX x: CGFloat, width: CGFloat) -> some View {
        TrimHandle()
            .frame(width: handleWidth)
            // A wider invisible area makes the handle easy to grab on touch screens.
            .contentShape(Rectangle().inset(by: -10))
            .offset(x: x - handleWidth / 2)
            // High priority: dragging a handle must not scroll or start the back gesture.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        onChange(edge, SessionLibraryLogic.time(xPosition: value.location.x, width: width, duration: duration))
                    }
            )
            // VoiceOver: each handle moves 1 second by swiping up or down (NFR-1).
            .accessibilityElement()
            .accessibilityLabel(edge == .start ? Text("Start") : Text("End"))
            .accessibilityValue(SessionLibraryLogic.formatTrimTime(range.time(of: edge)))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onChange(edge, range.time(of: edge) + 1)
                case .decrement: onChange(edge, range.time(of: edge) - 1)
                @unknown default: break
                }
            }
    }

    fileprivate static let space = "trimOverlay"
}

/// Darkens the parts outside the selection, with the rounded corners of the waveform background.
struct TrimDimming: View {
    let startX: CGFloat
    let endX: CGFloat
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.black.opacity(0.45)).frame(width: max(startX, 0))
            Rectangle().fill(.black.opacity(0.45)).frame(width: max(width - endX, 0)).offset(x: endX)
        }
        .frame(width: width, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Yellow bar of a trim edge.
struct TrimHandle: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(.yellow)
            .overlay {
                Capsule().fill(.black.opacity(0.5)).frame(width: 2, height: 16)
            }
    }
}

/// Vertical line at the playback position, when it is in the `visible` part; the only part that redraws
/// while playing.
struct Playhead: View {
    @ObservedObject var progress: PlaybackProgress
    let visible: ClosedRange<TimeInterval>

    var body: some View {
        GeometryReader { geometry in
            if visible.contains(progress.time) {
                let x = SessionLibraryLogic.xPosition(
                    time: progress.time - visible.lowerBound,
                    duration: visible.upperBound - visible.lowerBound,
                    width: geometry.size.width
                )
                Rectangle()
                    .fill(.primary)
                    .frame(width: 2)
                    .offset(x: x - 1)
            }
        }
        .allowsHitTesting(false)
    }
}

#Preview("Waveform") {
    let peaks = (0..<600).map { index in Float(abs(sin(Double(index) / 25))) * 0.8 }
    VStack(spacing: 16) {
        WaveformView(waveform: WaveformData(peaksPerSecond: 10, peaks: peaks), duration: 60)
        WaveformView(waveform: WaveformData(peaksPerSecond: 10, peaks: Array(peaks.prefix(250))), duration: 60, isLoading: true)
        WaveformView(waveform: nil, duration: 60, isLoading: true)
    }
    .frame(height: 360)
    .padding()
}

#Preview("Line style") {
    let peaks = (0..<600).map { index in Float(abs(sin(Double(index) / 25))) * 0.8 }
    WaveformView(waveform: WaveformData(peaksPerSecond: 10, peaks: peaks), duration: 60)
        .frame(height: 80)
        .padding()
        .environment(\.waveformStyle, .line)
}
