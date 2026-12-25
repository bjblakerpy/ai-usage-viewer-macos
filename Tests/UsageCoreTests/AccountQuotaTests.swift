import Foundation
import Testing
@testable import UsageCore

@Suite struct AccountQuotaTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func codexWeeklyPrimaryAndSeparatePool() throws {
        let data = Data(#"""
        {"id":2,"result":{
          "rateLimits":{"limitId":"codex","primary":{"usedPercent":16,"windowDurationMins":10080,"resetsAt":1800500000},"secondary":null},
          "rateLimitsByLimitId":{
            "codex":{"primary":{"usedPercent":16,"windowDurationMins":10080}},
            "other":{"limitName":"Other","primary":{"usedPercent":22,"windowDurationMins":300}}
          }
        }}
        """#.utf8)
        let rows = try AccountQuota.codex(data, now: now).limits
        #expect(rows.map(\.kind) == ["codex:weekly", "codex:session:other"])
        #expect(rows.map(\.remaining) == [84, 78])
        #expect(rows[0].resetsAt == Date(timeIntervalSince1970: 1_800_500_000))
    }

    @Test func codexErrorsDoNotBecomeUnusedAllowance() {
        #expect(throws: UsageError.decoding) {
            try AccountQuota.codex(Data(#"{"id":2,"error":{"code":401}}"#.utf8), now: now)
        }
    }

    @Test func independentGoogleWindowsAndMissingFractions() throws {
        let data = Data(#"""
        {"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
          {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.75,"reset_time":"2030-01-01T00:00:00Z"},
          {"id":"gemini-5h","window":"5h","remaining_fraction":0,"reset_time":"1970-01-01T00:00:00Z"},
          {"id":"missing","window":"5h"}
        ]}]}}}
        """#.utf8)
        let rows = try AccountQuota.antigravity(data, now: now).limits
        #expect(rows.map(\.remaining) == [75, 0])
        #expect(rows.map(\.group) == [.weekly, .session])
        #expect(rows[1].resetsAt == nil)
        #expect(!rows[1].isCurrent(at: now.addingTimeInterval(1801)))
    }

    @Test func dashboardRemainsIndependentOfAntigravityAndExpires() throws {
        let data = Data(#"{"provider":"gemini","observed":1800000000,"readings":{"session":{"used":23,"reset":1800000060},"weekly":{"used":101}}}"#.utf8)
        let dashboard = try JSONDecoder().decode(DashboardReading.self, from: data)
        #expect(dashboard.limits(now: now).map(\.kind) == ["gemini:session"])
        #expect(dashboard.limits(now: now).first?.remaining == 77)
        #expect(dashboard.limits(now: now.addingTimeInterval(61)).isEmpty)
    }
}
