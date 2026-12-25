import AppKit
import SwiftUI

struct PopoverView: View {
    let store: UsageStore
    let openSettings: () -> Void
    private var fmt: TimeFormatting { TimeFormatting() }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Subscription balances").font(.headline)
                Spacer()
                if store.isLoading { ProgressView().controlSize(.small) }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let claude = store.claudeLimits
                    let fromDashboard = claude.contains { store.dashboard[.claude]?.contains($0) == true }
                    section(.claude, claude, fromDashboard ? "Dashboard" : "Status line",
                            "Enable the Claude Code feed or connect the Claude dashboard.", Links.usagePage)
                    Divider()
                    section(.gemini, store.geminiLimits, "Dashboard",
                            "Connect the Chrome extension and open Usage limits.", Links.geminiUsagePage)
                    if store.showsCodex {
                        Divider()
                        section(.codex, store.codexLimits, store.codexSource,
                                "Sign in to Codex to read account limits.", Links.codexUsagePage)
                    }
                    if store.prefs.trackAntigravity {
                        Divider()
                        section(.antigravity, store.antigravityLimits, store.googleSource,
                                "Sign in to the Antigravity CLI or open Antigravity.", nil)
                    }
                }
                .padding(.trailing, 8)
            }
            .frame(height: min(510, (NSScreen.main?.visibleFrame.height ?? 800) - 170))
            Divider()
            HStack(spacing: 16) {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(!store.canRefresh)
                    .help("Check account limits and reread local feeds. Reload dashboard tabs for new browser readings.")
                Link("Connect dashboards", destination: Links.dashboardSetup)
                Spacer()
                Button { openSettings() } label: { Image(systemName: "gearshape") }
                    .keyboardShortcut(",").accessibilityLabel("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .keyboardShortcut("q").accessibilityLabel("Quit")
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(16)
        .frame(width: 380)
    }

    private func section(_ provider: Provider, _ rows: [UsageLimit], _ source: String,
                         _ hint: String, _ url: URL?) -> some View {
        let stale = store.staleProviders.contains(provider)
        let projections = store.projections
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let url {
                    Link(destination: url) {
                        Label(provider.displayName, systemImage: "arrow.up.right.square")
                    }
                } else {
                    Text(provider.displayName)
                }
                Spacer()
                if let date = rows.map(\.observedAt).min() {
                    let age = store.now.timeIntervalSince(date)
                    Text("\(source) · \(age < 60 ? "just now" : TimeFormatting.duration(age) + " ago")")
                        .font(.caption)
                        .foregroundStyle(stale || source == "Cached" ? Color.orange : Color.secondary)
                }
            }
            .font(.headline)
            if rows.isEmpty {
                Text(hint).font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(rows) { limit in
                    LimitRowView(limit: limit, projection: stale ? nil : projections[limit.kind],
                                 samples: store.history.samples(for: limit), now: store.now, fmt: fmt)
                }
                if stale {
                    Text("May be out of date. Refresh the source to check your balance.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }
}
