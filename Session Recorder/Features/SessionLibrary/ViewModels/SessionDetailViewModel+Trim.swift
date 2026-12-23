import Foundation

/// Trim mode (RF-5): drag start/end on the waveform, preview the range, save it as a new session.
extension SessionDetailViewModel {
    var isTrimming: Bool { trimRange != nil }

    /// Space / media play-pause: the selection while trimming, otherwise the whole session (RF-8).
    func togglePlaybackFromKeyboard() {
        if isPlaying {
            pause()
        } else if isTrimming {
            playSelection()
        } else {
            play()
        }
    }

    var canSaveTrim: Bool {
        guard let trimRange, !isSavingTrim else { return false }
        return SessionLibraryLogic.isValidTrim(trimRange, duration: duration)
    }

    func startTrim() {
        guard duration > 0, !session.isUnreadable else { return }
        pause()
        trimRange = TrimRange(start: 0, end: duration)
        trimEdge = nil
    }

    func cancelTrim() {
        pause()
        player.clearRangeEnd()
        trimRange = nil
        trimEdge = nil
    }

    /// Shows the 30 seconds around the start or the end in the zoomed waveform; nil hides it.
    func selectTrimEdge(_ edge: TrimEdge?) {
        trimEdge = edge
        centerTrimZoom()
    }

    /// Moves the start or the end. The zoomed waveform follows, except while dragging inside it
    /// (`keepsZoom`): the waveform must not move under the finger.
    func setTrimTime(_ time: TimeInterval, for edge: TrimEdge, keepsZoom: Bool = false) {
        guard let trimRange else { return }
        let range = switch edge {
        case .start: TrimRange(start: min(time, trimRange.end), end: trimRange.end)
        case .end: TrimRange(start: trimRange.start, end: max(time, trimRange.start))
        }
        self.trimRange = SessionLibraryLogic.clampedTrimRange(range, duration: duration)
        trimEdge = edge
        if !keepsZoom { centerTrimZoom() }
        followRangeWhilePlaying()
    }

    /// Fine adjustment buttons.
    func nudgeTrimEdge(by seconds: TimeInterval) {
        guard let trimEdge, let trimRange else { return }
        setTrimTime(SessionLibraryLogic.nudgedTrimTime(trimRange.time(of: trimEdge), by: seconds), for: trimEdge)
    }

    func centerTrimZoom() {
        guard let trimEdge, let trimRange else { return }
        trimZoomWindow = SessionLibraryLogic.trimZoomWindow(around: trimRange.time(of: trimEdge), duration: duration)
    }

    /// While the selection plays, moving a handle updates where playback stops; if the playhead ends up
    /// outside the selection, playback jumps to the edge being adjusted.
    private func followRangeWhilePlaying() {
        guard isPlaying, let trimRange else { return }
        let time = player.currentTime
        if time < trimRange.start || time >= trimRange.end {
            player.playRange(from: trimEdgePreviewStart(in: trimRange), to: trimRange.end)
        } else {
            player.setRangeEnd(trimRange.end)
        }
    }

    /// Where listening to the selected edge begins: the start, or a few seconds before the end.
    private func trimEdgePreviewStart(in range: TrimRange) -> TimeInterval {
        trimEdge == .end ? max(range.start, range.end - SessionLibraryLogic.trimEndPreviewSeconds) : range.start
    }

    /// Listens to the edge being adjusted: from the start, or the last seconds before the end.
    func playTrimEdge() {
        guard let trimRange else { return }
        let start = trimEdgePreviewStart(in: trimRange)
        if isPlaying { pause() }
        startPlayback { $0.playRange(from: start, to: trimRange.end) }
    }

    /// Plays only the selected range (stops at its end).
    func playSelection() {
        guard let trimRange else { return }
        if isPlaying { pause() }
        startPlayback { $0.playRange(from: trimRange.start, to: trimRange.end) }
    }

    /// Writes the range to a new session (the original is kept) and asks the library to open it.
    func saveTrim() {
        guard canSaveTrim, let trimRange else { return }
        pause()
        player.clearRangeEnd()
        isSavingTrim = true
        let url = session.url
        let name = SessionLibraryLogic.trimmedName(for: session.name, existingNames: trimContext.existingNames())
        let date = SessionLibraryLogic.trimmedRecordedDate(originalDate: session.recordedDate, range: trimRange)
        let context = trimContext
        let directory = trimContext.sessionsDirectory()
        Task { [weak self] in
            do {
                let newURL = try await Task.detached(priority: .userInitiated) {
                    try SessionLibraryStore(sessionsDirectory: directory).trim(url, range: trimRange, newName: name, recordedDate: date)
                }.value
                self?.isSavingTrim = false
                self?.trimRange = nil
                self?.trimEdge = nil
                context.didSave(newURL)
            } catch {
                self?.isSavingTrim = false
                self?.trimErrorMessage = (error as? SessionLibraryStore.TrimError) == .notEnoughStorage
                    ? LibraryNotice(kind: .notEnoughStorage).text
                    : LibraryNotice(kind: .operationFailed(message: String(localized: "The trimmed session could not be saved. Please try again.", comment: "Trim error"))).text
            }
        }
    }
}
