#if os(iOS)
import SwiftUI

/// Asks once whether to show recordings on the Lock Screen (live-activity RF-8).
struct LiveActivityOfferView: View {
    let onTurnOn: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            Image(systemName: "lock.iphone")
                .font(.system(size: 64))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                Text("See your recording on the Lock Screen")
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("A Live Activity shows that you are still recording, for how long, and whether it clipped, without unlocking.")
                    .multilineTextAlignment(.center)
                Text("You can change this later in Settings.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 420)
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                Button(action: onTurnOn) {
                    Text("Turn On")
                        .frame(maxWidth: 320)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button("Not Now", action: onNotNow)
                    .buttonStyle(.borderless)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .interactiveDismissDisabled()
    }
}

#Preview("Offer") {
    LiveActivityOfferView(onTurnOn: {}, onNotNow: {})
}

#Preview("Offer (Spanish)") {
    LiveActivityOfferView(onTurnOn: {}, onNotNow: {})
        .environment(\.locale, Locale(identifier: "es"))
}
#endif
