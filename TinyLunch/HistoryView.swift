import SwiftUI

struct HistoryView: View {
    @Bindable var model: AppModel
    var startMeal: () -> Void
    @State private var pendingDelete: Meal?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var emptyHistoryFocused: Bool
    var body: some View {
        NavigationStack {
            Group {
                if model.meals.isEmpty {
                    GeometryReader { proxy in
                        let short = proxy.size.height < 720
                        ScrollView {
                            emptyHistory(scale: short ? 0.72 : 1, top: short ? 28 : 52, bottom: 16)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    }
                } else {
                    List {
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("History")
                                    .display()
                                    .accessibilityAddTraits(.isHeader)
                                Text("Your saved meals, just as you left them.")
                                    .font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.padding(.vertical, 12)
                        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                        Section {
                            ForEach(model.meals) { meal in
                                NavigationLink { SavedMealView(meal: meal) { await model.delete(meal) } } label: {
                                    HStack(alignment: .top, spacing: 14) {
                                        if !typeSize.isAccessibilitySize {
                                            FoodBadge(name: meal.items.first?.name ?? "", size: 52)
                                        }
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(meal.title).font(.headline)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text(meal.calorieLabel).monospacedDigit().font(.subheadline.weight(.medium)).foregroundStyle(TinyLunchStyle.brand)
                                                .fixedSize(horizontal: false, vertical: true)
                                            if meal.isIncomplete {
                                                Text("Incomplete estimate").font(.caption).foregroundStyle(TinyLunchStyle.ink)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Text(meal.savedAt, format: .dateTime.day().month().hour().minute())
                                                .font(.caption).foregroundStyle(TinyLunchStyle.ink)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 5)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel(meal.historyAccessibilityLabel)
                                .accessibilityHint("Shows this saved meal. Use the Delete meal action to remove it.")
                                .accessibilityIdentifier("historyMeal-\(meal.title)")
                                .accessibilityAction(named: "Delete meal") { pendingDelete = meal }
                                .swipeActions { Button("Delete", role: .destructive) { pendingDelete = meal }.disabled(model.saving) }
                                .contextMenu { Button("Delete meal", systemImage: "trash", role: .destructive) { pendingDelete = meal }.disabled(model.saving) }
                                .listRowBackground(TinyLunchStyle.card)
                            }
                        }
                        Section {
                            Text("Saved on this iPhone. Choose Delete meal to remove one.")
                                .font(.body)
                                .foregroundStyle(TinyLunchStyle.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                // Clear of the row's rounded corners, which otherwise clip the last line's first letter.
                                .padding(.vertical, 12)
                        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                    }
                    .scrollContentBackground(.hidden)
                    // The same 24 pt column as the capture screens, with the title near the top.
                    .contentMargins(.horizontal, 24, for: .scrollContent)
                    .contentMargins(.top, 0, for: .scrollContent)
                    .listSectionSpacing(.compact)
                }
            }
            .pillTabBar()
            .tinylunchPaper()
            .navigationTitle("History")
            .toolbar(.hidden, for: .navigationBar)
            .alert("Delete this meal?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                Button("Delete meal", role: .destructive) {
                    if let meal = pendingDelete { Task { await model.delete(meal) } }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            }
            .onChange(of: model.meals.count) { previous, count in
                guard count < previous else { return }
                VoiceOverAnnouncement.post(String(localized: "Meal deleted."))
                guard count == 0 else { return }
                Task { @MainActor in emptyHistoryFocused = true }
            }
        }
    }

    private func emptyHistory(scale: CGFloat, top: CGFloat, bottom: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 22 * max(scale, 0.7)) {
            Text(model.historyLoaded ? "No saved meals" : "History unavailable")
                .display(34 * max(scale, 0.8), relativeTo: scale < 0.7 ? .title : .largeTitle)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($emptyHistoryFocused)
            if model.historyLoaded && !model.modelAvailability.allowsPhotoAnalysis {
                availabilityCard
            }
            Text(emptyHistoryMessage)
                .font(.body)
                .foregroundStyle(TinyLunchStyle.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.historyLoaded {
                Button { startMeal() } label: {
                    AccessibleActionLabel(title: "Start a meal", systemImage: "plus")
                }
                .buttonStyle(PrimaryAction(prominent: model.modelAvailability.allowsPhotoAnalysis))
                .accessibilityLabel("Start a meal")
                .accessibilityHint("Returns to the new meal screen.")
            } else {
                Button { Task { await model.refresh() } } label: {
                    AccessibleActionLabel(title: "Retry", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PrimaryAction())
                .accessibilityLabel("Retry")
                .accessibilityHint("Loads saved meals again.")
            }
            if model.historyLoaded && model.modelAvailability.allowsPhotoAnalysis { emptyBoard(scale: scale) }
            IconLabel(title: "Just meal details. No photos.", systemImage: "lock")
                .font(.footnote).foregroundStyle(TinyLunchStyle.ink)
                .accessibilityIdentifier("historyLocalNote")
        }
        .padding(.horizontal, 24)
        .padding(.top, top)
        .padding(.bottom, bottom)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func emptyBoard(scale: CGFloat) -> some View {
        PlateArt()
            .aspectRatio(PlateArt.size.width / PlateArt.size.height, contentMode: .fit)
            .frame(height: 200 * scale)
            .frame(maxWidth: .infinity)
    }

    private var availabilityCard: some View {
        AnalysisAvailabilityCard(
            state: model.modelAvailability,
            showsHistoryAction: false,
            retry: { Task { await model.refresh() } },
            openSettings: openSystemSettings,
            openHistory: {}
        )
    }

    private var emptyHistoryMessage: String {
        if !model.historyLoaded {
            return String(localized: "Your meals are still on this iPhone. Try loading them again.")
        }
        if !model.modelAvailability.allowsPhotoAnalysis {
            return String(localized: "Meals you save stay in this list, where you can open or delete them.")
        }
        return String(localized: "Tap Save after reviewing an estimate to keep the meal here.")
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

struct SavedMealView: View {
    let meal: Meal
    var delete: () async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(meal.title).display()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(meal.savedAt, format: .dateTime.day().month(.wide).year().hour().minute())
                        .foregroundStyle(TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                MealSummary(meal: meal, context: .saved)
                MedicalDisclaimer(prominent: false)
                Text("On your plate").display(22, relativeTo: .title3, color: TinyLunchStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 18) {
                    ForEach(meal.items) { item in
                        FoodRow(item: item)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(item.accessibilityDescription)
                            .accessibilityHint("Saved food. This record cannot be edited.")
                            .accessibilityIdentifier("savedFood-\(item.name)")
                        if item.id != meal.items.last?.id { Divider() }
                    }
                }.tinyLunchCard()
                IconLabel(title: "Saved as estimated. Your original details stay unchanged.", systemImage: "lock")
                    .font(.footnote).foregroundStyle(TinyLunchStyle.ink)
                Button(role: .destructive) { confirmingDelete = true } label: {
                    AccessibleActionLabel(title: "Delete meal", systemImage: "trash")
                }
                .buttonStyle(PrimaryAction(prominent: false))
                .accessibilityIdentifier("deleteSavedMeal")
                .accessibilityLabel("Delete meal")
                .accessibilityHint("Asks you to confirm before deleting this meal.")
            }.padding(24).padding(.bottom, 24)
        }
        .background(TinyLunchStyle.paper)
        .navigationTitle("Saved meal").navigationBarTitleDisplayMode(.inline)
        .alert("Delete this meal?", isPresented: $confirmingDelete) {
            Button("Delete meal", role: .destructive) {
                Task { if await delete() { dismiss() } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
