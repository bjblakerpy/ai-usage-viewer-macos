import Foundation
import Observation

@MainActor
@Observable
final class UsageStore {
    private(set) var feedLimits:   [UsageLimit] = []
    private(set) var history       = UsageHistory()
    private(set) var fetchState    = FetchState()
    private(set) var feedState:    StatusLineInstaller.State = .notInstalled
    private(set) var antigravity:  AntigravitySnapshot?
    private(set) var antigravityRunning = false
    private(set) var codex:        CodexSnapshot?
    private(set) var codexInstalled = CodexClient.isInstalled
    // Advanced every 10 s so projections, countdowns and staleness move on
    // their own between data updates.
    private(set) var now = Date()

    @ObservationIgnored let prefs: Preferences
    @ObservationIgnored let notifier = Notifier()
    @ObservationIgnored private let system = SystemMonitor()
    @ObservationIgnored private let antigravityClient = AntigravityClient()
    @ObservationIgnored private let codexClient = CodexClient()
    @ObservationIgnored private let installer = AppPaths.statusLineInstaller
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var firedAlerts: Set<String> = []
    @ObservationIgnored private var feedModified: Date?
    @ObservationIgnored private var historyDirty = false
    @ObservationIgnored private var loops: [Task<Void, Never>] = []

    private static let antigravityKey = "antigravity.v1"
    private static let codexKey = "codex.v1"
    private static let firedKey = "firedAlerts"

    private(set) var dashboard: [Provider: [UsageLimit]] = [:]
    private(set) var codexSource = "Cached"
    private(set) var googleSource = "Cached"
    private var checkingGoogle = false
    private var checkingCodex = false
    private var lastAttempt: Date?
    var isLoading: Bool { checkingGoogle || checkingCodex }
    var canRefresh: Bool { !isLoading }

    init(prefs: Preferences) {
        self.prefs = prefs
        if let data = try? Data(contentsOf: AppPaths.historyFile) {
            history = (try? JSONDecoder().decode(UsageHistory.self, from: data)) ?? UsageHistory()
        }
        if let data = defaults.data(forKey: Self.antigravityKey) {
            if var saved = try? JSONDecoder().decode(AntigravitySnapshot.self, from: data) {
                // Readings saved before Nov 2026 put " in Antigravity" in
                // model names; rows now name the service themselves.
                for i in saved.limits.indices {
                    saved.limits[i].title = saved.limits[i].title.replacingOccurrences(of: " in Antigravity", with: "")
                }
                antigravity = saved
            }
        }
        if let data = defaults.data(forKey: Self.codexKey) {
            codex = try? JSONDecoder().decode(CodexSnapshot.self, from: data)
        }
        firedAlerts = Set(defaults.stringArray(forKey: Self.firedKey) ?? [])
    }

    // MARK: Derived state

    var limits: [UsageLimit] { claudeLimits + geminiLimits + antigravityLimits + codexLimits }

    var claudeLimits: [UsageLimit] {
        UsageMerger.merge(api: dashboard[.claude] ?? [], feed: feedLimits, now: now)
    }

    var geminiLimits: [UsageLimit] {
        dashboard[.gemini]?.filter { $0.isCurrent(at: now) } ?? []
    }

    var antigravityLimits: [UsageLimit] {
        guard prefs.trackAntigravity, let antigravity else { return [] }
        return antigravity.limits.filter { $0.isCurrent(at: now) }
    }

    var codexLimits: [UsageLimit] {
        guard prefs.trackCodex, let codex else { return [] }
        return codex.limits.filter { $0.isCurrent(at: now) }
    }

    var showsCodex: Bool { prefs.trackCodex }
    var isFeedLive: Bool { FetchScheduler.isFeedActive(fetchState, now: now) }
    var staleProviders: Set<Provider> {
        Set(limits.filter { now.timeIntervalSince($0.observedAt) > 600 }.map(\.provider))
    }

    var projections: [String: Projection] {
        Dictionary(limits.map { ($0.kind, Projector.project($0, samples: history.samples(for: $0), now: now)) },
                   uniquingKeysWith: { a, _ in a })
    }
    func menuBar(fmt: TimeFormatting = TimeFormatting()) -> MenuBarPresentation {
        MenuBarPresenter.present(limits: limits, projections: projections, mode: prefs.menuBarMode,
                                 staleProviders: staleProviders, now: now, fmt: fmt)
    }

    // MARK: Lifecycle

    func start() {
        feedState = installer.state()
        notifier.start()
        system.onActive = { [weak self] in self?.nudge() }
        system.start()
        pollFeed()


        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                self?.nudge()
                try? await Task.sleep(for: .seconds(120))
            }
        })
        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                self?.now = Date()
                self?.pollFeed()
                self?.saveHistoryIfNeeded()
                self?.evaluateAlerts()
                try? await Task.sleep(for: .seconds(10))
            }
        })
    }

    func saveNow() { saveHistoryIfNeeded() }

    func nudge() {
        now = Date()
        guard now.timeIntervalSince(lastAttempt ?? .distantPast) >= 60 else { return }
        Task { await refresh() }
    }

    func refresh() async {
        now = Date()
        lastAttempt = now
        pollFeed()
        async let google: Void = refreshAntigravity()
        async let openAI: Void = refreshCodex()
        _ = await (google, openAI)
    }

    func refreshAntigravity() async {
        guard prefs.trackAntigravity, !checkingGoogle else { return }
        checkingGoogle = true
        defer { checkingGoogle = false }
        do {
            let snapshot: AntigravitySnapshot
            if let cli = try? await QuotaCLI.antigravity() {
                snapshot = cli
                googleSource = "CLI"
            } else if let data = try await antigravityClient.fetchStatus() {
                snapshot = try AntigravityParser.parse(data, now: Date(), previous: antigravity?.limits ?? [])
                googleSource = "Desktop"
            } else {
                throw UsageError.decoding
            }
            antigravityRunning = true
            antigravity = snapshot
            if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: Self.antigravityKey) }
            now = Date()
            dataChanged()
        } catch {
            antigravityRunning = false
            googleSource = "Cached"
        }
    }

    func refreshCodex() async {
        guard prefs.trackCodex, !checkingCodex else { return }
        checkingCodex = true
        defer { checkingCodex = false }
        codexInstalled = CodexClient.isInstalled || QuotaCLI.executable("codex") != nil
        let snapshot: CodexSnapshot
        if let live = try? await QuotaCLI.codex() {
            snapshot = live
            codexSource = "Account"
        } else if let log = await codexClient.latest(), log.fetchedAt > (codex?.fetchedAt ?? .distantPast) {
            snapshot = log
            codexSource = "Local log"
        } else {
            codexSource = "Cached"
            return
        }
        codex = snapshot
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: Self.codexKey) }
        now = Date()
        dataChanged()
    }

    private func pollFeed() {
        for provider in [Provider.claude, .gemini] {
            let url = AppPaths.supportDir.appendingPathComponent(provider.rawValue + "-dashboard.json")
            let reading = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(DashboardReading.self, from: $0) }
            let rows = reading?.provider == provider ? reading?.limits(now: now) : nil
            if dashboard[provider] != rows {
                dashboard[provider] = rows
                dataChanged()
            }
        }
        let url = installer.feedURL
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date, modified != feedModified,
              let data = try? Data(contentsOf: url) else { return }
        feedModified = modified
        now = Date()
        let parsed = StatusLineFeed.parse(data, observedAt: modified, now: now)
        guard !parsed.isEmpty else { return }
        feedLimits = parsed
        fetchState.feedUpdatedAt = modified
        dataChanged()
    }

    func installFeed() throws {
        defer { feedState = installer.state() }
        try installer.install()
    }

    func uninstallFeed() throws {
        defer { feedState = installer.state() }
        try installer.uninstall()
        feedLimits = []
        fetchState.feedUpdatedAt = nil
        feedModified = nil
    }

    func refreshFeedState() { feedState = installer.state() }

    // MARK: History and alerts

    private func dataChanged() {
        if history.record(limits) { historyDirty = true }
        evaluateAlerts()
    }

    private func evaluateAlerts() {
        let stale = staleProviders
        let fresh = limits.filter { !stale.contains($0.provider) }
        let actions = AlertPlanner.plan(limits: fresh, projections: projections, settings: prefs.alertSettings,
                                        fired: firedAlerts, now: now, fmt: TimeFormatting())
        guard !actions.isEmpty else { return }
        notifier.perform(actions)
        firedAlerts = AlertPlanner.prune(firedAlerts.union(actions.map(\.id)), now: now)
        defaults.set(Array(firedAlerts), forKey: Self.firedKey)
    }

    private func saveHistoryIfNeeded() {
        guard historyDirty else { return }
        history.prune(now: Date())
        do {
            try FileManager.default.createDirectory(at: AppPaths.supportDir, withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: AppPaths.historyFile, options: .atomic)
            historyDirty = false
        } catch {
            // Non-fatal: history is a nicety; try again next tick.
        }
    }
}
