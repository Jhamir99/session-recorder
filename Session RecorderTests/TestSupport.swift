import AVFoundation
import Foundation
@testable import Session_Recorder

/// Temporary folder deleted when the test that owns it ends.
nonisolated final class TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "Tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func folder(_ name: String) -> URL {
        url.appending(path: name, directoryHint: .isDirectory)
    }
}

nonisolated func fileExists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

nonisolated enum TestAudio {
    /// Sample values that 16-bit and 24-bit PCM store exactly, different in every channel.
    static func sample(frame: Int, channel: Int) -> Float {
        Float((frame * 7 + channel * 1000) % 65_536 - 32_768) / 32_768
    }

    @MainActor
    static func write(frames: Int, to writer: RecordingFileWriter) throws {
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: writer.processingFormat, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<writer.channelCount {
            for frame in 0..<frames {
                channels[channel][frame] = sample(frame: frame, channel: channel)
            }
        }
        try writer.write(buffer)
    }

    /// Session file with `sample` values in `folder`.
    @MainActor
    static func makeSession(
        named name: String,
        in folder: URL,
        frames: Int = 48_000,
        sampleRate: Double = 48_000,
        bitDepth: Int = 24
    ) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name + ".caf")
        let writer = try RecordingFileWriter(url: url, quality: RecordingQuality(sampleRate: sampleRate, bitDepth: bitDepth), channelCount: 2)
        try write(frames: frames, to: writer)
        writer.close()
        return url
    }

    /// Samples of every channel.
    static func read(_ url: URL) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return [] }
        try file.read(into: buffer)
        guard let channels = buffer.floatChannelData else { return [] }
        return (0..<Int(file.processingFormat.channelCount)).map { channel in
            Array(UnsafeBufferPointer(start: channels[channel], count: Int(buffer.frameLength)))
        }
    }

    static func expectedSamples(frames: Range<Int>) -> [[Float]] {
        (0..<2).map { channel in frames.map { sample(frame: $0, channel: channel) } }
    }
}
