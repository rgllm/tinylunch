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
                    let days = MealDay.group(model.meals)
                    List {
                        Section {
                            VStack(alignment: .leading, spacing: 16) {
                                Text("History")
                                    .display()
                                    .accessibilityAddTraits(.isHeader)
                                TodayCard(day: days.first { $0.id == MealDay.day(of: Date(), calendar: .current) })
                            }.padding(.top, 12)
                        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                        ForEach(days) { day in
                            Section {
                                ForEach(day.meals) { meal in mealRow(meal) }
                            } header: {
                                DayHeader(day: day)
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

    private func mealRow(_ meal: Meal) -> some View {
        NavigationLink {
            SavedMealView(meal: meal, hasUnsavedMeal: model.draft != nil || model.image != nil,
                          logAgain: { model.logAgain(meal); startMeal() },
                          edit: { model.edit(meal); startMeal() },
                          delete: { await model.delete(meal) })
        } label: {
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
                    Text(meal.savedAt, format: meal.savedTimeFormat)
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
        // The same tappable plate as the home screen, chef's table included.
        PlateHero()
            .frame(width: 215 * scale)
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
    enum Action { case logAgain, edit }
    let meal: Meal
    var hasUnsavedMeal: Bool
    var logAgain: () -> Void
    var edit: () -> Void
    var delete: () async -> Bool
    @State private var pendingAction: Action?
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
                            .accessibilityHint("Saved food. Choose Edit meal to change it.")
                            .accessibilityIdentifier("savedFood-\(item.name)")
                        if item.id != meal.items.last?.id { Divider() }
                    }
                }.tinyLunchCard()
                IconLabel(title: "Saved as estimated. It changes only when you edit it.", systemImage: "lock")
                    .font(.footnote).foregroundStyle(TinyLunchStyle.ink)
                Button { request(.logAgain) } label: {
                    AccessibleActionLabel(title: "Log again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("logMealAgain")
                .accessibilityHint("Starts a new meal with these foods and portions. It is saved only when you tap Save.")
                Button { request(.edit) } label: {
                    AccessibleActionLabel(title: "Edit meal", systemImage: "pencil")
                }
                .buttonStyle(PrimaryAction(prominent: false))
                .accessibilityIdentifier("editSavedMeal")
                .accessibilityHint("Opens this meal for changes. Saving replaces it and keeps its date.")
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
        .confirmationDialog("Replace your unsaved meal?", isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            Button("Replace unsaved meal", role: .destructive) {
                if let pendingAction { perform(pendingAction) }
            }
        } message: {
            Text("The meal you haven’t saved yet will be discarded.")
        }
    }

    private func request(_ action: Action) {
        if hasUnsavedMeal { pendingAction = action } else { perform(action) }
    }

    private func perform(_ action: Action) {
        pendingAction = nil
        dismiss()
        switch action {
        case .logAgain: logAgain()
        case .edit: edit()
        }
    }
}

/// Today's known total, meal count and completeness, read as one VoiceOver element.
struct TodayCard: View {
    let day: MealDay?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(TinyLunchStyle.ink)
                .padding(.bottom, 4)
            if let day {
                if day.isLowerBound {
                    Text("At least")
                        .font(.headline)
                        .foregroundStyle(TinyLunchStyle.brand)
                }
                Text(day.totalLabel)
                    .display(48)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text("^[\(day.meals.count) meal](inflect: true) saved")
                    .font(.subheadline)
                    .foregroundStyle(TinyLunchStyle.ink)
                if day.isIncomplete {
                    IconLabel(title: "Incomplete estimate", systemImage: "circle.lefthalf.filled")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TinyLunchStyle.ink)
                }
            } else {
                Text("Nothing saved today")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Meals you save today add up here.")
                    .font(.subheadline)
                    .foregroundStyle(TinyLunchStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28)
                .fill(TinyLunchStyle.card)
                .overlay {
                    RoundedRectangle(cornerRadius: 28).fill(LinearGradient(
                        colors: [TinyLunchStyle.brand.opacity(0.16), TinyLunchStyle.brand.opacity(0.04)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("todayCard")
    }

    private var accessibilityText: String {
        guard let day else { return String(localized: "Today, nothing saved yet") }
        var parts = [String(localized: "Today"), day.spokenEnergy,
                     String(AttributedString(localized: "^[\(day.meals.count) meal](inflect: true) saved").characters)]
        if day.isIncomplete { parts.append(String(localized: "Incomplete estimate")) }
        return parts.joined(separator: ", ")
    }
}

/// Section header with the day and its known total.
struct DayHeader: View {
    let day: MealDay

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { title; Spacer(); total }
            VStack(alignment: .leading, spacing: 2) { title; total }
        }
        .textCase(nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.title()), \(day.spokenEnergy)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("dayHeader")
    }

    private var title: some View {
        Text(day.title())
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var total: some View {
        Text(day.energyLabel)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(TinyLunchStyle.brand)
            .fixedSize(horizontal: false, vertical: true)
    }
}
