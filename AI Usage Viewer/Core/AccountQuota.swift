import Foundation

nonisolated extension UsageLimit {
    var remaining: Double { max(0, min(100, 100 - percent)) }

    func isCurrent(at now: Date) -> Bool {
        resetsAt.map { $0 > now } ?? (now.timeIntervalSince(observedAt) < 1800)
    }
}

nonisolated enum AccountQuota {
    struct Bucket: Decodable {
        let id, window: String
        let remaining_fraction: Double?
        let reset_time: String?
    }
    struct Group: Decodable {
        let name: String
        let buckets: [Bucket]
    }
    struct Quota: Decodable { let groups: [Group] }
    struct Envelope: Decodable {
        struct Command: Decodable { let name: String; let data: Quota }
        let command: Command
    }

    static func antigravity(_ data: Data, now: Date) throws -> AntigravitySnapshot {
        let decoder = JSONDecoder()
        let quota: Quota
        if let envelope = try? decoder.decode(Envelope.self, from: data), envelope.command.name == "usage" {
            quota = envelope.command.data
        } else {
            quota = try decoder.decode(Quota.self, from: data)
        }
        var limits = [UsageLimit]()
        for group in quota.groups {
            for bucket in group.buckets {
                guard let fraction = bucket.remaining_fraction, (0...1).contains(fraction) else { continue }
                let reset = bucket.reset_time.flatMap(HTTPParsing.isoDate)
                let window: LimitGroup = switch bucket.window {
                case "weekly": .weekly
                case "5h": .session
                default: .other
                }
                let label = window == .weekly ? "Weekly" : bucket.window
                let kind = "antigravity:" + bucket.id
                guard !limits.contains(where: { $0.kind == kind }) else { continue }
                limits.append(UsageLimit(kind: kind, group: window, title: "\(group.name) · \(label)",
                                         percent: ((1 - fraction) * 1000).rounded() / 10,
                                         resetsAt: reset?.timeIntervalSince1970 == 0 ? nil : reset,
                                         observedAt: now, provider: .antigravity))
            }
        }
        limits = limits.filter { $0.isCurrent(at: now) }
        guard !limits.isEmpty else { throw UsageError.decoding }
        return AntigravitySnapshot(limits: limits, fetchedAt: now)
    }

    static func codex(_ data: Data, now: Date) throws -> CodexSnapshot {
        typealias Object = [String: Any]
        guard let rpc = try JSONSerialization.jsonObject(with: data) as? Object,
              rpc["id"] as? Int == 2, let result = rpc["result"] as? Object else { throw UsageError.decoding }
        let main = result["rateLimits"] as? Object ?? [:]
        let primaryID = main["limitId"] as? String ?? "codex"
        var groups = result["rateLimitsByLimitId"] as? [String: Object] ?? [:]
        if !main.isEmpty { groups[primaryID] = main }
        var limits = [UsageLimit]()
        for id in [primaryID] + groups.keys.filter({ $0 != primaryID }).sorted() {
            guard let rates = groups[id] else { continue }
            for key in ["primary", "secondary"] {
                guard let w = rates[key] as? Object,
                      let duration = w["windowDurationMins"] as? Int, (1...525600).contains(duration),
                      let used = w["usedPercent"] as? Double, used >= 0 else { continue }
                var fields: Object = ["window_minutes": duration, "used_percent": used]
                fields["resets_at"] = w["resetsAt"]
                guard var limit = CodexParser.limit(from: fields, observedAt: now),
                      limit.isCurrent(at: now) else { continue }
                if id != primaryID {
                    limit.kind += ":" + id
                    limit.title += " · " + (rates["limitName"] as? String ?? id)
                }
                if !limits.contains(where: { $0.kind == limit.kind }) { limits.append(limit) }
            }
        }
        guard !limits.isEmpty else { throw UsageError.decoding }
        return CodexSnapshot(limits: limits, planName: CodexParser.planName(main["planType"] as? String), fetchedAt: now)
    }
}
