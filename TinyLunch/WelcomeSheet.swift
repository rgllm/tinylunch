import SwiftUI

/// First-launch explanation of what TinyLunch does, what it needs, and whether this iPhone can estimate meals right now.
struct WelcomeSheet: View {
    static let dismissedKey = "welcomeDismissed"

    let availability: AnalysisAvailabilityState
    var retry: () -> Void
    var openSettings: () -> Void
    var openHistory: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Welcome to TinyLunch")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                    VStack(alignment: .leading, spacing: 14) {
                        IconLabel(title: "Take or choose a photo of your meal.", systemImage: "camera")
                        IconLabel(title: "Check the foods, portions and calorie estimate, then save.", systemImage: "slider.horizontal.3")
                        IconLabel(title: "Everything stays on this iPhone. No account.", systemImage: "lock.iphone")
                    }
                    .font(.body)
                    Text("What it needs")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("An iPhone with Apple Intelligence turned on. Estimates run on the on-device model.")
                        .font(.body)
                        .foregroundStyle(TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    status
                    MedicalDisclaimer(prominent: false)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(TinyLunchStyle.paper)
            .accessibilityIdentifier("welcomeSheet")
            .safeAreaInset(edge: .bottom) {
                Button { dismiss() } label: {
                    Text(availability.allowsPhotoAnalysis ? "Get started" : "Continue")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("dismissWelcome")
                .accessibilityHint("Closes this introduction. It won’t appear again.")
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(TinyLunchStyle.paper)
            }
        }
        .tint(TinyLunchStyle.accent)
        .presentationDragIndicator(.visible)
        .onAppear { Task { @MainActor in titleFocused = true } }
    }

    @ViewBuilder private var status: some View {
        if availability.allowsPhotoAnalysis {
            IconLabel(title: "Apple Intelligence is ready on this iPhone.", systemImage: "checkmark.circle.fill")
                .font(.body.weight(.semibold))
                .padding(12)
                .background(TinyLunchStyle.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityIdentifier("welcomeModelReady")
        } else {
            AnalysisAvailabilityCard(
                state: availability,
                retry: retry,
                openSettings: openSettings,
                openHistory: { dismiss(); openHistory() }
            )
        }
    }
}
