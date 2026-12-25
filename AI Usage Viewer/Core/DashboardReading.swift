import Foundation

nonisolated struct DashboardReading: Decodable {
    struct Row: Decodable {
        let used: Double
        let reset: TimeInterval?
    }
    let provider: Provider
    let observed: TimeInterval
    let readings: [String: Row]

    func limits(now: Date) -> [UsageLimit] {
        let at = Date(timeIntervalSince1970: observed)
        guard [.claude, .gemini].contains(provider), at <= now.addingTimeInterval(10) else { return [] }
        return [LimitGroup.session, .weekly].compactMap { group in
            guard let row = readings[group.rawValue], (0...100).contains(row.used) else { return nil }
            let kind = group == .session ? UsageLimit.sessionKind : UsageLimit.weeklyAllKind
            let limit = UsageLimit(kind: provider == .claude ? kind : "gemini:" + kind,
                                   group: group, title: group == .session ? "Session (5-hour)" : "Weekly",
                                   percent: row.used, resetsAt: row.reset.map(Date.init(timeIntervalSince1970:)),
                                   observedAt: at, provider: provider)
            return limit.isCurrent(at: now) ? limit : nil
        }
    }
}
