// ios/SyncFit/SyncFit/Views/HomeView.swift
import SwiftUI

struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(PlanStore.self) private var plan
    @Environment(WorkoutStore.self) private var workout
    @State private var selectedDow: Int = 0
    @State private var hasInitializedSelection = false
    @State private var syncing = false
    @State private var syncError: String?
    // The draft the live sheet is showing. Held independently of
    // workout.activeDraft so a successful submit (which clears activeDraft) does
    // NOT collapse the sheet — it stays alive to present the summary cover.
    @State private var sheetDraft: WorkoutDraft?
    @Environment(\.scenePhase) private var scenePhase

    private static let weekdayFull = [
        "Sunday", "Monday", "Tuesday", "Wednesday",
        "Thursday", "Friday", "Saturday"
    ]

    private var resolved: ResolvedWeek? {
        guard let w = plan.planWeek else { return nil }
        return PlanResolver.resolveWeek(w, now: Date(), tz: Config.appTimeZone)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if case .stale = plan.planFetchStatus {
                        staleBanner
                    }
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(DRColor.bgIos.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .refreshable { await plan.fetchPlan() }
            .safeAreaInset(edge: .bottom) {
                if let draft = workout.activeDraft {
                    ResumeBar(draft: draft) { sheetDraft = draft }
                }
            }
            .sheet(item: $sheetDraft) { draft in
                LiveWorkoutView(
                    draft: draft,
                    onMinimize: { sheetDraft = nil; workout.saveDraftNow() },
                    onDiscard: { sheetDraft = nil; workout.discardDraft() },
                    onSubmit: { await workout.submitWorkout() },
                    onFinished: { sheetDraft = nil },
                    loadExercises: { await workout.loadExerciseNames() }
                )
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { workout.saveDraftNow() }
            }
            .onAppear {
                // Cache-hit case: planWeek is already set from PlanStore.init
                // before first paint. Initialize selectedDow synchronously so
                // the first frame shows today selected, not Sunday.
                initializeSelectedDowIfNeeded()
            }
            .task {
                await plan.fetchPlan()
                // Cold-start case: no cache, fetch completed, plan now exists.
                initializeSelectedDowIfNeeded()
            }
            // Note: deliberately no .onChange(of: plan.planWeek). Once the
            // user has selected a day (programmatically or by tap), subsequent
            // refreshes preserve their selection — refreshing the plan should
            // not silently snap them back to today.
            .alert("Sync error",
                   isPresented: Binding(get: { syncError != nil },
                                        set: { if !$0 { syncError = nil } })) {
                Button("OK", role: .cancel) { syncError = nil }
            } message: {
                Text(syncError ?? "")
            }
        }
    }

    // MARK: content

    @ViewBuilder
    private var content: some View {
        if plan.planWeek == nil {
            switch plan.planFetchStatus {
            case .loading, .idle:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            case .failed:
                Text("Couldn't load your plan. Pull to refresh.")
                    .font(.system(size: 14))
                    .foregroundStyle(DRColor.textMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            case .ok, .stale:
                EmptyView()
            }
        } else if plan.planWeek?.days.isEmpty == true {
            Text("No plan yet. Open the web app at syncfit-chi.vercel.app to create one.")
                .font(.system(size: 13))
                .foregroundStyle(DRColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 24)
        } else if let r = resolved {
            sectionLabel("This week")
            WeekStrip(days: r.days, todayDow: r.todayDow, selectedDow: $selectedDow)
            sectionLabel(dayLabel(r: r))
            PlanDetailCard(
                day: r.days[selectedDow],
                workoutActive: workout.activeDraft != nil,
                onStart: startCTA(for: r.days[selectedDow])
            )
            if workout.activeDraft == nil {
                Button {
                    workout.startEmpty()
                    sheetDraft = workout.activeDraft
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                        Text("Start an empty workout").font(.custom(DRFont.body, size: 14).weight(.semibold))
                    }
                    .foregroundStyle(DRColor.link)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity).padding(.top, 6)
            }
        }
    }

    // MARK: toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            // iOS 26 Liquid Glass toolbar wraps items in an icon-button-sized
            // capsule by default; .fixedSize forces the Text to claim its
            // natural width so 'SyncFit' isn't truncated to 'S...'.
            Text("SyncFit")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DRColor.primary)
                .fixedSize(horizontal: true, vertical: false)
        }
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: 10) {
                Button {
                    Task {
                        syncing = true; defer { syncing = false }
                        syncError = nil
                        do {
                            try await session.syncNow()
                        } catch APIClientError.unauthorized {
                            syncError = "Pairing expired — re-pair this device."
                        } catch {
                            syncError = "Sync failed. Try again."
                        }
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(DRColor.text)
                }
                .disabled(syncing)

                if let d = session.lastSyncedAt {
                    Text("synced \(Self.timeOnly(d))")
                        .font(.system(size: 10))
                        .foregroundStyle(DRColor.textMuted)
                }

                Menu {
                    Button("Unpair this device", role: .destructive) {
                        session.unpair()
                        plan.clearForSignOut()
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(DRColor.text)
                }
            }
        }
    }

    // MARK: bits

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.72)
            .foregroundStyle(DRColor.textMuted)
            .padding(.top, 4)
    }

    private func dayLabel(r: ResolvedWeek) -> String {
        let name = Self.weekdayFull[selectedDow]
        return selectedDow == r.todayDow ? "\(name) · today" : name
    }

    // One-shot default to today's dow, gated by `hasInitializedSelection` so
    // a refresh (or a user tap) is never overwritten by a subsequent fetch.
    private func initializeSelectedDowIfNeeded() {
        guard !hasInitializedSelection, let r = resolved else { return }
        selectedDow = r.todayDow
        hasInitializedSelection = true
    }

    private func startCTA(for day: ResolvedDay) -> (() -> Void)? {
        guard case .session(let p) = day else { return nil }
        return {
            workout.startFromPlan(p)
            sheetDraft = workout.activeDraft
        }
    }

    private var staleBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 11, weight: .semibold))
            Text("offline — last updated \(Self.relativeAgo(plan.planFetchedAt))")
                .font(.system(size: 11))
        }
        .foregroundStyle(DRColor.textMuted)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DRRadius.sm)
                .fill(DRColor.accentOchre.opacity(0.12))
        )
    }

    private static func relativeAgo(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: d, relativeTo: Date())
    }

    private static func timeOnly(_ d: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: d)
    }
}
