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
        TabView(selection: $tab) {
            Tab("New meal", systemImage: "camera", value: 0) {
                CaptureView(model: model, showHistory: { tab = 1 }, editorPresented: $editorPresented, welcomePresented: welcomePresented)
            }
            Tab("History", systemImage: "clock", value: 1) { HistoryView(model: model, startMeal: { tab = 0 }) }
        }
        .tint(TinyLunchStyle.accent)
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

/// Column sizes for the New meal screen. The first one that fits above the floating tab bar is used.
private struct HomeMetrics {
    var spacing: CGFloat
    var plate: CGFloat
    var plateGap: CGFloat
    var subtitleGap: CGFloat
    var top: CGFloat
    var bottom: CGFloat
    var largeHero: Bool
    var showsPlate: Bool = true

    static let regular = HomeMetrics(spacing: 24, plate: 250, plateGap: 12, subtitleGap: 8, top: 18, bottom: 20, largeHero: true)
    static let medium = HomeMetrics(spacing: 16, plate: 180, plateGap: 8, subtitleGap: 6, top: 12, bottom: 16, largeHero: true)
    static let compact = HomeMetrics(spacing: 10, plate: 120, plateGap: 4, subtitleGap: 4, top: 8, bottom: 12, largeHero: true)
    static let dense = HomeMetrics(spacing: 4, plate: 64, plateGap: 2, subtitleGap: 2, top: 4, bottom: 8, largeHero: false)
    /// Used while the availability card is on screen. The plate would push the caption off a short phone.
    static let card = HomeMetrics(spacing: 10, plate: 0, plateGap: 0, subtitleGap: 4, top: 8, bottom: 12, largeHero: true, showsPlate: false)
    static let cardDense = HomeMetrics(spacing: 4, plate: 0, plateGap: 0, subtitleGap: 2, top: 4, bottom: 4, largeHero: false, showsPlate: false)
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
    @State private var pendingSavedDelete: Meal?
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

    private var fitsHomeAboveTabBar: Bool {
        model.draft == nil && !typeSize.isAccessibilitySize
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if fitsHomeAboveTabBar {
                        GeometryReader { proxy in
                            // One column sized to the safe area. Several copies time out the accessibility audit.
                            ScrollView { homeColumn(homeMetrics(for: proxy.size.height)) }
                                .clearsFloatingTabBar()
                                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                        }
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView { homeColumn(.regular) }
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
                // At accessibility sizes a pinned bar would cover most of the review, so it scrolls with it.
                if let meal = model.draft, !typeSize.isAccessibilitySize { saveBar(meal) }
            }
            .tinylunchPaper()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(editing == nil ? .visible : .hidden, for: .tabBar)
            .toolbar {
                if model.draft != nil || model.image != nil || !typeSize.isAccessibilitySize {
                    ToolbarItem(placement: .topBarTrailing) {
                        if model.draft != nil || model.image != nil {
                            Button { discard = true } label: {
                                if typeSize.isAccessibilitySize {
                                    Image(systemName: "arrow.counterclockwise")
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                } else {
                                    Label("Start over", systemImage: "arrow.counterclockwise")
                                }
                            }
                            .accessibilityLabel("Start over")
                            .accessibilityHint("Discards this unsaved meal.")
                            .disabled(model.saving)
                        } else {
                            aboutPrivacyButton
                        }
                    }
                }
            }
            .confirmationDialog(model.isEditingSavedMeal ? "Discard these changes?" : "Discard this unsaved meal?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { model.reset() }
            }
            .confirmationDialog("Delete this meal?", isPresented: Binding(get: { pendingSavedDelete != nil }, set: { if !$0 { pendingSavedDelete = nil } }), titleVisibility: .visible) {
                Button("Delete meal", role: .destructive) {
                    if let meal = pendingSavedDelete { Task { await model.delete(meal) } }
                    pendingSavedDelete = nil
                }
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
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--show-toast") { toast = true }
            }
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

    private func homeMetrics(for height: CGFloat) -> HomeMetrics {
        let blocked = !model.modelAvailability.allowsPhotoAnalysis
        if blocked {
            return height >= 820 ? .card : .cardDense
        }
        if height >= 900 { return .regular }
        if height >= 800 { return .medium }
        if height >= 600 { return .compact }
        return .dense
    }

    private func homeColumn(_ metrics: HomeMetrics) -> some View {
        VStack(spacing: metrics.spacing) {
            if typeSize.isAccessibilitySize {
                HStack(alignment: .center, spacing: 12) {
                    wordmark(resistsCompression: false)
                    if model.draft == nil && model.image == nil {
                        aboutPrivacyButton
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            } else {
                wordmark(resistsCompression: true)
            }
            if !model.modelAvailability.allowsPhotoAnalysis {
                availabilityCard
            }
            if let meal = model.draft {
                review(meal)
            } else {
                captureContent(metrics)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, metrics.top)
        .padding(.bottom, metrics.bottom)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func captureContent(_ metrics: HomeMetrics) -> some View {
        let hasImage = model.image != nil
        return VStack(spacing: metrics.spacing) {
            if let image = model.image {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Check your photo")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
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
            } else if model.savedNotice, let saved = model.savedMeal {
                VStack(alignment: .leading, spacing: 12) {
                    Label(model.savedWasEdit ? "Changes saved" : "Meal saved", systemImage: "checkmark.circle.fill")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($savedFocused)
                    Text(saved.title).font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("savedMealTitle")
                    Text(saved.isIncomplete ? "Known foods subtotal" : "Estimated meal total")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(saved.calorieLabel).font(.title2.weight(.semibold)).monospacedDigit()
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
                                      delete: { pendingSavedDelete = saved })
                    } label: {
                        AccessibleActionLabel(title: "View saved meal", systemImage: "list.bullet.rectangle")
                    }
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("viewSavedMeal")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if model.modelAvailability.allowsPhotoAnalysis {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estimate your meal")
                        .font(.system(metrics.largeHero ? .largeTitle : .title, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($heroFocused)
                    Text("Take or choose a food photo, then check the foods and portions before saving.")
                        .font(.subheadline).foregroundStyle(TinyLunchStyle.ink).padding(.top, metrics.subtitleGap)
                        .fixedSize(horizontal: false, vertical: true)
                    if metrics.showsPlate && !typeSize.isAccessibilitySize {
                        EmojiPlate(height: metrics.plate).padding(.top, metrics.plateGap).frame(maxWidth: .infinity)
                    }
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
                if model.image != nil {
                    Button { model.analyze() } label: {
                        AccessibleActionLabel(title: "Analyze meal", systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryAction(prominent: model.modelAvailability.allowsPhotoAnalysis))
                    .disabled(!model.modelAvailability.allowsPhotoAnalysis || model.busy || model.importing)
                    .accessibilityLabel("Analyze meal")
                    .accessibilityHint(model.modelAvailability.allowsPhotoAnalysis ? "Estimates this meal on your iPhone." : model.modelAvailability.explanation)
                    .accessibilityFocused($captureFocus, equals: .analyze)
                } else {
                    Button { Task { await openCamera() } } label: {
                        AccessibleActionLabel(title: "Take photo", systemImage: "camera.fill")
                    }
                    .buttonStyle(PrimaryAction(prominent: model.modelAvailability.allowsPhotoAnalysis && !model.savedNotice))
                    .disabled(model.busy || model.importing)
                    .accessibilityLabel("Take photo")
                    .accessibilityHint("Opens the camera to photograph a meal.")
                    .accessibilityFocused($captureFocus, equals: .takePhoto)
                }
                PhotosPicker(selection: $selection, matching: .images) {
                    AccessibleActionLabel(title: hasImage ? "Replace photo" : "Choose photo", systemImage: "photo.on.rectangle")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 22))
                }
                .disabled(model.busy || model.importing)
                .accessibilityLabel(hasImage ? "Replace photo" : "Choose photo")
                .accessibilityHint(hasImage ? "Selects a different photo." : "Selects one photo from your library.")
                if model.image != nil {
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
            }

            MedicalDisclaimer(prominent: false)

            if typeSize.isAccessibilitySize && model.modelAvailability.allowsPhotoAnalysis && model.image == nil && !model.savedNotice { EmojiPlate() }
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
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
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
            MealSummary(meal: meal)
            MedicalDisclaimer(prominent: false)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text("On your plate")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(meal.items.count) items")
                        .font(.subheadline).foregroundStyle(TinyLunchStyle.ink)
                        .accessibilityLabel("\(meal.items.count) items")
                }
            } else {
                HStack {
                    Text("On your plate").font(.system(.title3, design: .rounded, weight: .bold))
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
                        .overlay {
                            // An outline: food rows draw an opaque card behind their text.
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(TinyLunchStyle.accent, lineWidth: 2)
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
            }.padding(.horizontal, 18).background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 26))
            Text("Tap a food to correct it. Portions are suggestions until you confirm them.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if typeSize.isAccessibilitySize { saveControls(meal) }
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
        VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack { saveEstimateLabel(meal); Spacer(); Text(meal.calorieLabel).monospacedDigit().font(.headline) }
                VStack(alignment: .leading, spacing: 4) { saveEstimateLabel(meal); Text(meal.calorieLabel).monospacedDigit().font(.headline) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            saveControls(meal)
        }.padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 10)
            .background(TinyLunchStyle.paper)
            .overlay(alignment: .top) { Divider() }
    }

    private func saveControls(_ meal: Meal) -> some View {
        VStack(spacing: 8) {
            Button { Task { await model.save() } } label: {
                HStack(alignment: .center, spacing: 8) {
                    if model.saving {
                        ProgressView().tint(.white).accessibilityHidden(true)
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
            Text("Only the details. Never the photo.")
                .font(.caption).foregroundStyle(TinyLunchStyle.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func saveEstimateLabel(_ meal: Meal) -> some View {
        Text(meal.isIncomplete ? "Known foods subtotal · Incomplete estimate" : "Estimated meal total")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var aboutPrivacyButton: some View {
        Button {
            privacySource = .toolbar
            privacy = true
        } label: {
            if typeSize.isAccessibilitySize {
                Image(systemName: "lock.iphone")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            } else {
                Label("About privacy", systemImage: "lock.iphone")
            }
        }
        .accessibilityLabel("About privacy")
        .accessibilityHint("Shows how TinyLunch stays on your iPhone and that it is not a medical device.")
        .accessibilityIdentifier("aboutPrivacy")
        .accessibilityFocused($privacyReturnFocus, equals: .toolbar)
    }

    private func wordmark(resistsCompression: Bool) -> some View {
        Text("TinyLunch")
            .font(.system(.title, design: .rounded, weight: .bold))
            .tracking(typeSize >= .xxxLarge ? 0 : -1.5)
            .foregroundStyle(TinyLunchStyle.accent)
            .lineLimit(1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.5 : 1)
            .fixedSize(horizontal: resistsCompression, vertical: false)
            .frame(maxWidth: resistsCompression ? nil : .infinity, minHeight: 44, alignment: .leading)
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
            ProgressView().accessibilityHidden(true)
            Text(status)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityFocused($activityFocused)
                .accessibilityIdentifier("analysisActivity")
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
                button(action).buttonStyle(.borderedProminent)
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

