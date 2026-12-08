import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var editorPresented = false
    @State private var welcomePresented = false
    @AppStorage(WelcomeSheet.dismissedKey) private var welcomeDismissed = false
    @Environment(\.openURL) private var openURL
    var body: some View {
        // The draft and photo live in the model, so only the selected tab needs to exist.
        Group {
            if tab == 0 {
                CaptureView(model: model, showHistory: { tab = 1 }, editorPresented: $editorPresented, welcomePresented: welcomePresented)
            } else {
                HistoryView(model: model, startMeal: { tab = 0 })
            }
        }
        .environment(\.tabSelection, $tab)
        .tint(TinyLunchStyle.brand)
        .task {
            // A launch to log a meal goes straight to the camera; the welcome waits for a normal launch.
            let launchedForCamera = LaunchRouter.shared.cameraRequested
            await model.refresh()
            if !welcomeDismissed && !launchedForCamera { welcomePresented = true }
        }
        .onChange(of: LaunchRouter.shared.cameraRequested, initial: true) { _, requested in
            if requested { tab = 0 }
        }
        .sheet(isPresented: $welcomePresented, onDismiss: { welcomeDismissed = true }) {
            WelcomeSheet(
                availability: model.modelAvailability,
                retry: { Task { await model.refresh() } },
                openSettings: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } },
                openHistory: { tab = 1 }
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
        .alert(model.issue?.cause.title ?? "", isPresented: Binding(get: {
            model.issue != nil && model.issue?.cause != .correction && !editorPresented
        }, set: { if !$0 { model.issue = nil } })) {
            if let recovery = model.issue?.recovery {
                Button(recovery.title) { Task { await model.recoverIssue(recovery) } }
            }
            Button(model.issue?.cause.dismissal ?? String(localized: "Keep reviewing"), role: .cancel) { model.issue = nil }
        } message: { Text(model.issue?.message ?? "") }
        #if DEBUG
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--marketing-dark") ? .dark : nil)
        #endif
    }
}

struct CaptureView: View {
    @Bindable var model: AppModel
    var showHistory: () -> Void
    @Binding var editorPresented: Bool
    var welcomePresented: Bool
    @State private var selection: PhotosPickerItem?
    @State private var camera = false
    @State private var cameraDidCapture = false
    @State private var permissionDenied = false
    @State private var editing: FoodItem?
    @State private var editorReturnID: UUID?
    @State private var editorWasNewFood = false
    @State private var discard = false
    @State private var privacy = false
    @State private var privacySource = PrivacySource.toolbar
    @State private var toast = false
    @State private var suppressEstimateAnnouncement = false
    @State private var imageAtImportStart: UIImage?
    /// The food a photo chip points to, highlighted briefly after scrolling to it.
    @State private var chipTarget: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var focusedFood: UUID?
    @AccessibilityFocusState private var addFoodFocused: Bool
    @AccessibilityFocusState private var savedFocused: Bool
    @AccessibilityFocusState private var reviewHeadingFocused: Bool
    @AccessibilityFocusState private var heroFocused: Bool
    @AccessibilityFocusState private var activityFocused: Bool
    @AccessibilityFocusState private var wordmarkFocused: Bool
    @AccessibilityFocusState private var captureFocus: CaptureFocus?
    @AccessibilityFocusState private var privacyReturnFocus: PrivacySource?

    private enum CaptureFocus: Hashable { case takePhoto, retake, analyze }
    private enum PrivacySource: Hashable { case toolbar, footer }

    /// The most recent saved meal, drawn on the home plate. Never the unsaved draft.
    private var lastMeal: Meal? { model.historyLoaded ? model.meals.first : nil }

    /// No photo and no draft: the home screen, with its own header instead of a navigation bar.
    private var isHome: Bool { model.draft == nil && model.image == nil }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if isHome {
                        homeScreen
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView { homeColumn }
                                .clearsFloatingTabBar()
                                .onChange(of: chipTarget) { _, id in
                                    guard let id else { return }
                                    // Rows use their own ID space: the chips share the food IDs.
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                                        proxy.scrollTo(Self.rowScrollID(id), anchor: .center)
                                    }
                                }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                if let meal = model.draft { saveBar(meal) }
            }
            .pillTabBar()
            .tinylunchPaper()
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(model.isEditingSavedMeal ? "Discard these changes?" : "Discard this unsaved meal?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { model.reset() }
            }
            .sheet(item: $editing, onDismiss: {
                editorPresented = false
                restoreFoodFocus()
            }) { item in
                FoodEditor(
                    item: item,
                    busy: model.busy,
                    allowsIdentityEdit: model.modelAvailability.allowsTextEstimate,
                    catalog: model.catalog,
                    issue: model.issue,
                    dismissIssue: { model.issue = nil },
                    recoverIssue: { recovery in Task { await model.recoverIssue(recovery) } },
                    cancel: model.cancel
                ) { correction in
                    model.update(item, correction: correction, onSuccess: { editing = nil })
                }.interactiveDismissDisabled()
                    .onAppear { editorPresented = true }
            }
            .sheet(isPresented: $privacy, onDismiss: {
                let source = privacySource
                Task { @MainActor in privacyReturnFocus = source }
            }) { PrivacySheet(health: model.health) }
            .sheet(isPresented: $toast, onDismiss: {
                Task { @MainActor in wordmarkFocused = true }
            }) { SurpriseSheet(kind: .toast) }
            .onChange(of: LaunchRouter.shared.cameraRequested, initial: true) { handleCameraRequest() }
            .onChange(of: model.availabilityChecked) { handleCameraRequest() }
            .fullScreenCover(isPresented: $camera, onDismiss: restoreCaptureFocus) {
                CameraView { image in
                    cameraDidCapture = true
                    model.receiveCapture(image)
                }.ignoresSafeArea()
            }
            .alert("Camera access is off", isPresented: $permissionDenied) {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow camera access in Settings, or choose a photo instead.") }
            .onChange(of: selection) { _, value in
                if let value { model.importPhoto(value); selection = nil }
            }
            .sensoryFeedback(.success, trigger: model.savedNotice) { _, saved in saved }
            .sensoryFeedback(.selection, trigger: toast)
            .sensoryFeedback(trigger: model.draft?.items.count) { old, new in
                guard let old, let new, new < old else { return nil }
                return .impact(weight: .light)
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--show-toast") { toast = true }
            }
            #endif
            .onChange(of: model.savedNotice) { _, saved in
                guard saved else { return }
                Task { @MainActor in savedFocused = true }
            }
            .onChange(of: model.busy) { _, busy in
                guard busy else { return }
                guard editing == nil else { return }
                Task { @MainActor in activityFocused = true }
            }
            .onChange(of: model.importing) { _, importing in
                if importing {
                    imageAtImportStart = model.image
                    VoiceOverAnnouncement.post(String(localized: "Importing photo."))
                    Task { @MainActor in activityFocused = true }
                } else if let image = model.image, image !== imageAtImportStart, model.draft == nil, model.error == nil {
                    VoiceOverAnnouncement.post(String(localized: "Photo ready to analyze."))
                    Task { @MainActor in captureFocus = .analyze }
                }
            }
            .onChange(of: estimateKey) { previous, key in
                if suppressEstimateAnnouncement {
                    suppressEstimateAnnouncement = false
                    return
                }
                guard let key, key != previous, let meal = model.draft else { return }
                let isFirst = previous == nil
                VoiceOverAnnouncement.post(estimateMessage(for: meal, isFirst: isFirst))
                guard isFirst else { return }
                Task { @MainActor in reviewHeadingFocused = true }
            }
            .onChange(of: discard) { _, showing in
                guard !showing, model.draft == nil, model.image == nil else { return }
                Task { @MainActor in heroFocused = true }
            }
        }
    }

    private var estimateKey: String? {
        model.draft.map { meal in
            meal.items.map { item in
                [
                    item.id.uuidString,
                    item.name,
                    item.preparation,
                    item.grams.map { String($0) } ?? "",
                    item.calories.map { String($0) } ?? "",
                    item.portionConfirmed ? "1" : "0"
                ].joined(separator: ":")
            }.joined(separator: "|")
        }
    }

    private func estimateMessage(for meal: Meal, isFirst: Bool) -> String {
        let lead = isFirst ? String(localized: "Estimate ready.") : String(localized: "Estimate updated.")
        if meal.calories == nil {
            return "\(lead) \(String(localized: "No foods could be estimated.")) \(String(localized: "Incomplete estimate"))."
        }
        let kind = meal.isIncomplete ? String(localized: "Known foods subtotal") : String(localized: "Estimated meal total")
        var message = "\(lead) \(kind) \(meal.spokenEnergy)."
        if meal.isIncomplete {
            message += " \(String(localized: "Incomplete estimate"))."
        }
        return message
    }

    private func edit(_ item: FoodItem) {
        editorReturnID = item.id
        editorWasNewFood = item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        editing = item
    }

    private static func rowScrollID(_ id: UUID) -> String { "foodRow-\(id.uuidString)" }

    private func selectFoodFromChip(_ id: UUID) {
        chipTarget = id
        Task { @MainActor in
            focusedFood = id
            try? await Task.sleep(for: .seconds(1.5))
            if chipTarget == id {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { chipTarget = nil }
            }
        }
    }

    private func remove(_ item: FoodItem) {
        suppressEstimateAnnouncement = true
        model.draft?.items.removeAll { $0.id == item.id }
        VoiceOverAnnouncement.post(String(localized: "Removed \(item.name)."))
        Task { @MainActor in addFoodFocused = true }
    }

    private func restoreFoodFocus() {
        let id = editorReturnID
        let wasNew = editorWasNewFood
        Task { @MainActor in
            if let id, model.draft?.items.contains(where: { $0.id == id }) == true {
                focusedFood = id
            } else if wasNew {
                addFoodFocused = true
            }
        }
    }

    private func restoreCaptureFocus() {
        let captured = cameraDidCapture
        cameraDidCapture = false
        Task { @MainActor in
            if captured {
                VoiceOverAnnouncement.post(String(localized: "Photo ready to analyze."))
                captureFocus = .analyze
            } else if model.image == nil {
                captureFocus = .takePhoto
            } else {
                captureFocus = .retake
            }
        }
    }

    /// The home screen: header, the plate with the last saved meal, and the capture buttons resting above the tab bar.
    private var homeScreen: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    // Saving works without Apple Intelligence (edits, Log again, catalog foods), so it is always acknowledged.
                    if model.savedNotice, let saved = model.savedMeal {
                        savedNotice(saved).padding(.top, 24)
                    }
                    if !model.modelAvailability.allowsPhotoAnalysis {
                        availabilityCard.padding(.top, 16)
                        Text(preparationExplanation)
                            .font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 16)
                            .accessibilityIdentifier("preparePhotoExplanation")
                    } else if !model.savedNotice || model.savedMeal == nil {
                        if !typeSize.isAccessibilitySize { PlateHero(meal: lastMeal).padding(.top, 12) }
                        Label(mealtime.title, systemImage: mealtime.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TinyLunchStyle.brand)
                            .padding(.top, 16)
                        Text("What’s on your plate?")
                            .display(46)
                            .tracking(-0.9)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($heroFocused)
                        if let lastMeal {
                            LastPlateStats(meal: lastMeal).padding(.top, 18)
                        } else {
                            Text("Take or choose a food photo, then check the foods and portions before saving.")
                                .font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 12)
                        }
                    }
                    Spacer(minLength: 24)
                    if model.busy || model.importing { activityRow.padding(.bottom, 12) }
                    captureButtons
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Take photo and Choose photo side by side, stacked at accessibility sizes.
    private var captureButtons: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return row {
            Button { Task { await openCamera() } } label: {
                AccessibleActionLabel(title: "Take photo", systemImage: "camera.fill")
            }
            .buttonStyle(PrimaryAction(prominent: model.modelAvailability.allowsPhotoAnalysis && !model.savedNotice))
            .disabled(model.busy || model.importing)
            .accessibilityLabel("Take photo")
            .accessibilityHint("Opens the camera to photograph a meal.")
            .accessibilityFocused($captureFocus, equals: .takePhoto)
            // PhotosPicker's label closure is nonisolated, so it reads the type size captured here.
            let stacked = typeSize.isAccessibilitySize
            PhotosPicker(selection: $selection, matching: .images) {
                Text("Choose photo")
                    .font(.headline)
                    .foregroundStyle(TinyLunchStyle.brand)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: !stacked, vertical: true)
                    .frame(maxWidth: stacked ? .infinity : nil, minHeight: 58)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
            }
            .disabled(model.busy || model.importing)
            .accessibilityLabel("Choose photo")
            .accessibilityHint("Selects one photo from your library.")
        }
    }

    private static let signOffs: [LocalizedStringKey] = ["Bon appétit.", "Plate noted.", "Saved, crumbs and all.", "Tucked away on this iPhone."]

    /// A mealtime greeting for the home heading. Playful only: it never suggests what or when to eat.
    private var mealtime: (title: LocalizedStringKey, symbol: String) {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<11: ("Breakfast o’clock", "sun.horizon")
        case 11..<15: ("Lunchtime", "sun.max")
        case 15..<18: ("Snack o’clock", "cup.and.saucer")
        case 18..<22: ("Dinnertime", "fork.knife")
        default: ("Late-night bite", "moon.stars")
        }
    }

    private func savedNotice(_ saved: Meal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(model.savedWasEdit ? "Changes saved" : "Meal saved", systemImage: "checkmark.circle.fill")
                .display(34, relativeTo: .largeTitle)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($savedFocused)
                .accessibilityIdentifier("savedNoticeTitle")
                .overlay { FoodBurst() }
            Text(Self.signOffs[abs(saved.id.hashValue) % Self.signOffs.count])
                .font(.headline)
                .foregroundStyle(TinyLunchStyle.brand)
            Text(saved.title).font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("savedMealTitle")
            Text(saved.isIncomplete ? "Known foods subtotal" : "Estimated meal total")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(saved.calorieLabel).display(28, relativeTo: .title, color: TinyLunchStyle.ink).monospacedDigit()
                .accessibilityLabel(saved.spokenEnergy)
            if saved.isIncomplete { Text("Incomplete estimate").font(.subheadline) }
            Text("Just the details, never the photo.").font(.subheadline).foregroundStyle(.secondary)
            if let message = model.health.message {
                IconLabel(title: "\(message)", systemImage: "heart.text.square")
                    .font(.subheadline)
                    .foregroundStyle(TinyLunchStyle.ink)
                    .accessibilityIdentifier("healthMessage")
            }
            NavigationLink {
                SavedMealView(meal: saved, hasUnsavedMeal: false,
                              logAgain: { model.logAgain(saved) },
                              edit: { model.edit(saved) },
                              delete: { await model.delete(saved) })
            } label: {
                AccessibleActionLabel(title: "View saved meal", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(PrimaryAction())
            .accessibilityIdentifier("viewSavedMeal")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A photo or a draft: the photo check or the review, under the navigation bar's Start over.
    private var homeColumn: some View {
        VStack(spacing: 24) {
            header
            if !model.modelAvailability.allowsPhotoAnalysis {
                availabilityCard
            }
            if let meal = model.draft {
                review(meal)
            } else {
                captureContent
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var captureContent: some View {
        VStack(spacing: 24) {
            if let image = model.image {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Check your photo")
                        .display()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($heroFocused)
                    Text("Keep the whole meal in view. You can adjust the estimate next.")
                        .foregroundStyle(TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: typeSize.isAccessibilitySize ? 180 : 310)
                        .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 28))
                        .accessibilityLabel("Selected food photo")
                        .accessibilityHint("Preview of the meal you can analyze.")
                        .accessibilityAddTraits(.isImage)
                    photoNoteField
                }
            }

            if !model.modelAvailability.allowsPhotoAnalysis {
                Text(preparationExplanation)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("preparePhotoExplanation")
            }

            VStack(spacing: 12) {
                if model.busy || model.importing { activityRow }
                Button { model.analyze() } label: {
                    AccessibleActionLabel(title: "Analyze meal", systemImage: "sparkles")
                }
                .buttonStyle(PrimaryAction(prominent: model.modelAvailability.allowsPhotoAnalysis))
                .disabled(!model.modelAvailability.allowsPhotoAnalysis || model.busy || model.importing)
                .accessibilityLabel("Analyze meal")
                .accessibilityHint(model.modelAvailability.allowsPhotoAnalysis ? "Estimates this meal on your iPhone." : model.modelAvailability.explanation)
                .accessibilityFocused($captureFocus, equals: .analyze)
                let pickerLabel = AccessibleActionLabel(title: "Replace photo", systemImage: "photo.on.rectangle")
                PhotosPicker(selection: $selection, matching: .images) {
                    pickerLabel
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(TinyLunchStyle.card, in: Capsule())
                }
                .disabled(model.busy || model.importing)
                .accessibilityLabel("Replace photo")
                .accessibilityHint("Selects a different photo.")
                Button { Task { await openCamera() } } label: {
                    Text("Retake photo")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(model.busy || model.importing)
                .accessibilityHint("Opens the camera to replace this photo.")
                .accessibilityFocused($captureFocus, equals: .retake)
            }

            MedicalDisclaimer(prominent: false)

            Button {
                privacySource = .footer
                privacy = true
            } label: {
                Text("On your iPhone. Just for you.")
                    .font(.subheadline)
                    .foregroundStyle(TinyLunchStyle.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .accessibilityLabel("On your iPhone. Just for you.")
            .accessibilityHint("Shows how TinyLunch stays on your iPhone and that it is not a medical device.")
            .accessibilityIdentifier("onDeviceCaption")
            .accessibilityFocused($privacyReturnFocus, equals: .footer)
        }
    }

    private func review(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.isEditingSavedMeal ? "Edit saved meal" : "Let’s take a look.")
                    .display()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($reviewHeadingFocused)
                Text(model.isEditingSavedMeal ? "Saving replaces the meal and keeps its date." : "A starting point, with room to adjust.")
                    .foregroundStyle(TinyLunchStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let photo = model.draftPhoto {
                ReviewPhotoCard(image: photo, items: meal.items, select: selectFoodFromChip)
            }
            if let note = model.draftNote {
                IconLabel(title: "Estimated with your note: “\(note)”. The note isn’t saved.", systemImage: "text.bubble")
                    .font(.subheadline)
                    .foregroundStyle(TinyLunchStyle.ink)
                    .padding(12)
                    .background(TinyLunchStyle.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("draftNote")
            }
            MealSummary(meal: meal).popIn()
            MedicalDisclaimer(prominent: false)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text("On your plate")
                        .display(22, relativeTo: .title3, color: TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(meal.items.count) items")
                        .font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                        .accessibilityLabel("\(meal.items.count) items")
                }
            } else {
                HStack {
                    Text("On your plate").display(22, relativeTo: .title3, color: TinyLunchStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(meal.items.count) items").font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                }
            }
            VStack(spacing: 0) {
                ForEach(meal.items) { item in
                    let row = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    row {
                        Button { edit(item) } label: { FoodRow(item: item) }
                            .buttonStyle(.plain)
                            .tint(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .layoutPriority(1)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(item.accessibilityDescription)
                            .accessibilityHint("Corrects this food and its portion. Use the actions to correct or remove it.")
                            .accessibilityIdentifier("editFood-\(item.name)")
                            .accessibilityFocused($focusedFood, equals: item.id)
                            .accessibilityAction(named: "Correct food") { edit(item) }
                            .accessibilityAction(named: "Remove food") { remove(item) }
                        Menu {
                            Button("Correct food", systemImage: "pencil") { edit(item) }
                            Button("Remove food", systemImage: "minus.circle", role: .destructive) { remove(item) }
                        } label: {
                            if typeSize.isAccessibilitySize {
                                AccessibleActionLabel(title: "Options", systemImage: "ellipsis")
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            } else {
                                Image(systemName: "ellipsis")
                                    .font(.body)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                        .accessibilityLabel("Options for \(item.name)")
                        .accessibilityHint("Correct or remove this food.")
                        .accessibilityIdentifier("foodOptions-\(item.name)")
                    }.padding(.vertical, 16).disabled(model.busy || model.saving)
                    .popIn(delay: 0.15 + 0.08 * Double(meal.items.firstIndex { $0.id == item.id } ?? 0))
                    .overlay {
                        // An outline: food rows draw an opaque card behind their text.
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(TinyLunchStyle.brand, lineWidth: 2)
                            .padding(.horizontal, -10)
                            .opacity(chipTarget == item.id ? 1 : 0)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .id(Self.rowScrollID(item.id))
                    if item.id != meal.items.last?.id { Divider() }
                }
                if meal.items.isEmpty {
                    Text("Nothing on the plate yet. Add a food to continue.")
                        .foregroundStyle(TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 20)
                }
                Divider()
                Button {
                    edit(FoodItem(name: "", grams: nil, kcalPer100g: nil, preparation: ""))
                } label: {
                    AccessibleActionLabel(title: "Add food", systemImage: "plus.circle")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                }
                .disabled(model.busy || model.saving)
                .accessibilityLabel("Add food")
                .accessibilityHint("Adds a food using the local catalog or an on-device model estimate.")
                .accessibilityFocused($addFoodFocused)
            }.padding(.horizontal, 18).background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 28))
            Text("Tap a food to correct it. Portions are suggestions until you confirm them.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var photoNoteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Anything the photo can’t show?")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            TextField("For example, olive oil, about 300 g", text: $model.photoNote)
                .submitLabel(.done)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 14))
                .disabled(model.busy || model.importing)
                .onChange(of: model.photoNote) { _, note in
                    if note.count > MealEstimateMapping.maxNoteLength {
                        model.photoNote = String(note.prefix(MealEstimateMapping.maxNoteLength))
                    }
                }
                .accessibilityLabel("Anything the photo can’t show?")
                .accessibilityHint("Optional. For example cooking oil, sauces or weight. Up to 200 characters. Used for this estimate only and not saved.")
                .accessibilityIdentifier("photoNote")
            if model.photoNote.count > 150 {
                Text("\(model.photoNote.count) of 200 characters")
                    .font(.caption).foregroundStyle(TinyLunchStyle.ink)
            }
        }
    }

    private func saveBar(_ meal: Meal) -> some View {
        // The bar stays pinned, so at accessibility sizes it keeps only the action and a capped
        // type size. The summary card above already reads the total and its completeness.
        VStack(spacing: 8) {
            if !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack { saveEstimateLabel(meal); Spacer(); Text(meal.calorieLabel).display(22, relativeTo: .headline, color: TinyLunchStyle.ink).monospacedDigit() }
                    VStack(alignment: .leading, spacing: 4) { saveEstimateLabel(meal); Text(meal.calorieLabel).display(22, relativeTo: .headline, color: TinyLunchStyle.ink).monospacedDigit() }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Button { Task { await model.save() } } label: {
                HStack(alignment: .center, spacing: 8) {
                    if model.saving {
                        ProgressView().tint(TinyLunchStyle.onBrand).accessibilityHidden(true)
                    }
                    Text(model.saving ? "Saving…" : model.isEditingSavedMeal ? "Save changes" : "Save meal")
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .center : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .center : .leading)
                    if !model.saving && !typeSize.isAccessibilitySize {
                        Image(systemName: "arrow.down.to.line").accessibilityHidden(true)
                    }
                }
            }.buttonStyle(PrimaryAction())
                .disabled(model.busy || model.saving || meal.items.isEmpty || !model.historyLoaded)
                .accessibilityIdentifier("saveMeal")
                .accessibilityLabel(model.saving ? "Saving meal" : model.isEditingSavedMeal ? "Save changes" : "Save meal")
                .accessibilityHint("Saves meal details on this iPhone. The photo is not saved.")
            if !typeSize.isAccessibilitySize {
                Text("Only the details. Never the photo.")
                    .font(.caption).foregroundStyle(TinyLunchStyle.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 10)
            .background(TinyLunchStyle.paper)
            .overlay(alignment: .top) { Divider() }
    }

    private func saveEstimateLabel(_ meal: Meal) -> some View {
        Text(meal.isIncomplete ? "Known foods subtotal · Incomplete estimate" : "Estimated meal total")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The wordmark row every capture screen opens with, in place of a navigation bar.
    /// Home offers privacy details; a photo or draft offers Start over.
    private var header: some View {
        HStack(spacing: 12) {
            wordmark
            Spacer(minLength: 0)
            if isHome {
                aboutPrivacyButton
            } else {
                Button { discard = true } label: { headerIcon("arrow.counterclockwise") }
                    .buttonStyle(.plain)
                    .disabled(model.saving)
                    .accessibilityLabel("Start over")
                    .accessibilityHint("Discards this unsaved meal.")
            }
        }
    }

    private func headerIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(TinyLunchStyle.brand)
            .frame(width: 44, height: 44)
            .background(TinyLunchStyle.soft, in: Circle())
            .contentShape(Circle())
    }

    private var aboutPrivacyButton: some View {
        Button {
            privacySource = .toolbar
            privacy = true
        } label: {
            headerIcon("lock")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About privacy")
        .accessibilityHint("Shows how TinyLunch stays on your iPhone and that it is not a medical device.")
        .accessibilityIdentifier("aboutPrivacy")
        .accessibilityFocused($privacyReturnFocus, equals: .toolbar)
    }

    private var wordmark: some View {
        Text("TinyLunch")
            .display(22, relativeTo: .title2)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.8) { toast = true }
            .accessibilityLabel("TinyLunch")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("tinyLunchWordmark")
            .accessibilityFocused($wordmarkFocused)
            .accessibilityAction(named: "A little toast") { toast = true }
    }

    private var activityRow: some View {
        let status = model.importing ? "Importing photo…" : "Estimating on your iPhone…"
        return HStack(alignment: .center, spacing: 16) {
            SpinningPlate()
            VStack(alignment: .leading, spacing: 2) {
                Text(status)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityFocused($activityFocused)
                    .accessibilityIdentifier("analysisActivity")
                if !model.importing { KitchenChatter() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancel") { model.cancel() }
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityHint(model.importing ? "Stops importing this photo." : "Stops this estimate and keeps your photo.")
        }
        .tinyLunchCard()
    }

    private var availabilityCard: some View {
        AnalysisAvailabilityCard(
            state: model.modelAvailability,
            emphasizesRecovery: model.draft == nil && !model.savedNotice,
            retry: { Task { await model.refresh() } },
            openSettings: openSystemSettings,
            openHistory: showHistory
        )
    }

    private var preparationExplanation: LocalizedStringKey {
        switch model.modelAvailability.status {
        case .deviceNotEligible, .visionUnavailable:
            "Photo analysis is unavailable on this iPhone. You can still view and delete saved meals in History."
        case .ready, .appleIntelligenceNotEnabled, .modelNotReady, .unavailable:
            "You can prepare a photo for later. Analysis waits until the on-device model is ready. Keep TinyLunch open to retain your unsaved photo."
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// "Log a meal" from Siri, Spotlight or a control. Waits for the first availability check.
    private func handleCameraRequest() {
        let router = LaunchRouter.shared
        guard router.cameraRequested, model.availabilityChecked else { return }
        router.cameraRequested = false
        let sheetShown = editing != nil || privacy || toast || discard || welcomePresented
        guard LaunchRouter.opensCamera(analysisReady: model.modelAvailability.allowsPhotoAnalysis,
                                       hasUnsavedMeal: model.draft != nil || model.image != nil,
                                       sheetShown: sheetShown) else { return }
        Task { await openCamera() }
    }

    private func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            model.issue = PresentationIssue(cause: .camera, message: String(localized: "A camera is not available on this device. Choose a photo instead."))
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: camera = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { permissionDenied = true }
        default: permissionDenied = true
        }
    }
}

struct AnalysisAvailabilityCard: View {
    let state: AnalysisAvailabilityState
    var emphasizesRecovery = true
    var showsHistoryAction = true
    var retry: () -> Void
    var openSettings: () -> Void
    var openHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: state.symbol)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                Text(state.title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.primary)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("photoAnalysisUnavailable")
            Text(state.explanation)
                .font(.footnote)
                .foregroundStyle(TinyLunchStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("analysisAvailabilityExplanation")
            actions
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TinyLunchStyle.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analysisUnavailableCard")
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { actionButtons }
            VStack(alignment: .leading, spacing: 0) { actionButtons }
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if let action = state.primaryAction, includes(action) {
            if emphasizesRecovery {
                button(action).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            } else {
                button(action).buttonStyle(.borderless)
            }
        }
        if let action = state.secondaryAction, includes(action) {
            button(action).buttonStyle(.borderless)
        }
        if showsHistoryAction, state.primaryAction != .openHistory, state.secondaryAction != .openHistory {
            button(.openHistory).buttonStyle(.borderless)
        }
    }

    private func includes(_ action: AnalysisAvailabilityState.Action) -> Bool {
        showsHistoryAction || action != .openHistory
    }

    private func button(_ action: AnalysisAvailabilityState.Action) -> some View {
        Button {
            switch action {
            case .openSettings: openSettings()
            case .retry: retry()
            case .openHistory: openHistory()
            }
        } label: {
            Text(action.title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier(action.accessibilityIdentifier)
        .accessibilityHint(action.accessibilityHint)
    }
}

