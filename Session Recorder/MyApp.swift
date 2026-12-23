import SwiftUI

@main struct MyApp: App {
    /// One settings store for every window and the Mac Settings window (settings RF-1).
    @StateObject private var settingsStore = AppSettingsStore()
    /// One sessions folder for every window (sessions-folder RF-1).
    @StateObject private var foldersStore = SessionsFolderStore()
    /// One recorder and one audio source for every window: the audio session is shared by the whole app, so a
    /// second window must not reconfigure it during a recording. `@State`, not `@StateObject`: only the windows
    /// observe them, so live recording info does not rebuild the scenes.
    @State private var audioSourceViewModel = AudioSourceSelectionViewModel()
    @State private var recordingViewModel = RecordingViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(
                audioSourceViewModel: audioSourceViewModel,
                recordingViewModel: recordingViewModel,
                settingsStore: settingsStore,
                foldersStore: foldersStore
            )
        }
        #if os(macOS)
        // Comfortable first size on Mac; the window can still be resized (macOS remembers the last size).
        .defaultSize(width: 900, height: 620)
        #endif
        .commands {
            RecordingCommands()
            SessionLibraryCommands()
        }
        #if os(macOS)
        Settings {
            SettingsView()
                .environmentObject(settingsStore)
                .environmentObject(foldersStore)
        }
        #endif
    }
}
