import Foundation
import Testing
@testable import Session_Recorder

/// Device and channel selection (audio-devices-list RF-7).
@MainActor
struct AudioDeviceSelectionTests {
    private let builtIn = AudioInputDevice(id: "mic", displayName: "Microphone", channels: [])
    private let mixer = AudioInputDevice(id: "mixer", displayName: "Mixer", channels: [], isExternal: true)
    private let interface = AudioInputDevice(id: "interface", displayName: "Interface", channels: [], isExternal: true)
    private let channels = (1...4).map { AudioInputChannel(id: "ch\($0)", number: $0, name: nil) }

    @Test func launchPrefersTheLastDeviceAndThenAnExternalOne() {
        let devices = [builtIn, mixer]
        #expect(AudioDeviceSelectionHelper.launchSelection(devices: devices, lastSelectedDeviceID: "mic") == "mic")
        #expect(AudioDeviceSelectionHelper.launchSelection(devices: devices, lastSelectedDeviceID: "gone") == "mixer")
        #expect(AudioDeviceSelectionHelper.launchSelection(devices: [builtIn], lastSelectedDeviceID: nil) == "mic")
        #expect(AudioDeviceSelectionHelper.launchSelection(devices: [], lastSelectedDeviceID: "mic") == nil)
    }

    @Test func connectingNeverReplacesAnExternalDevice() {
        let devices = [builtIn, mixer, interface]
        #expect(AudioDeviceSelectionHelper.selectionOnConnect(previousDeviceIDs: ["mic", "mixer"], devices: devices, selectedDeviceID: "mixer") == nil)
        #expect(AudioDeviceSelectionHelper.selectionOnConnect(previousDeviceIDs: ["mic", "mixer"], devices: devices, selectedDeviceID: "mic") == "interface")
        #expect(AudioDeviceSelectionHelper.selectionOnConnect(previousDeviceIDs: ["mic", "mixer", "interface"], devices: devices, selectedDeviceID: "mic") == nil)
    }

    @Test func disconnectedDeviceIsReplacedAndSelectedAgain() {
        #expect(AudioDeviceSelectionHelper.fallbackOnDisconnect(devices: [builtIn, mixer], disconnectedDeviceID: "mixer") == "mic")
        #expect(AudioDeviceSelectionHelper.fallbackOnDisconnect(devices: [mixer], disconnectedDeviceID: "mixer") == nil)
        func reselection(manualChange: Bool, devices: [AudioInputDevice]) -> String? {
            AudioDeviceSelectionHelper.reselectionOnReconnect(replacedDeviceID: "mixer", userChangedSourceManually: manualChange, devices: devices)
        }
        #expect(reselection(manualChange: false, devices: [builtIn, mixer]) == "mixer")
        #expect(reselection(manualChange: true, devices: [builtIn, mixer]) == nil)
        #expect(reselection(manualChange: false, devices: [builtIn]) == nil)
    }

    @Test func savedChannelsAreRestoredOnlyWhenTheyExist() {
        func restored(_ selection: ChannelSelection, reliable: Bool = true) -> ChannelSelection? {
            AudioDeviceSelectionHelper.restoreSelection(savedSelection: selection, isDeviceReliablyIdentified: reliable, availableChannels: channels).selection
        }
        let pair = ChannelSelection.stereo(leftChannelID: "ch3", rightChannelID: "ch4")
        #expect(restored(pair) == pair)
        #expect(restored(pair, reliable: false) == nil)
        #expect(restored(.stereo(leftChannelID: "ch4", rightChannelID: "ch5")) == nil)
        #expect(restored(.stereo(leftChannelID: "ch1", rightChannelID: "ch1")) == nil)
        #expect(restored(.mono(channelID: "ch9")) == nil)
    }

    @Test func summaryKeepsTheLeftRightOrder() {
        func summary(_ selection: ChannelSelection?) -> AudioSourceSummary {
            AudioDeviceSelectionHelper.sourceSummary(deviceLabel: "Mixer", permission: .granted, availableChannels: channels, selection: selection)
        }
        #expect(summary(.stereo(leftChannelID: "ch3", rightChannelID: "ch1"))
            == .selected(deviceLabel: "Mixer", mode: .stereo, channelNumbers: [3, 1]))
        #expect(summary(.mono(channelID: "ch9")) == .noValidChannel(deviceLabel: "Mixer"))
        #expect(summary(nil) == .noValidChannel(deviceLabel: "Mixer"))
    }

    @Test func devicesWithTheSameNameAreNumbered() {
        let twin = AudioInputDevice(id: "mixer2", displayName: "Mixer", channels: [], isExternal: true)
        let labels = AudioDeviceSelectionHelper.disambiguateDeviceNames([mixer, builtIn, twin]).map(\.displayLabel)
        #expect(labels == ["Mixer (1)", "Microphone", "Mixer (2)"])
    }
}
