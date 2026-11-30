import Foundation
import Testing
@testable import UsageBall

@Test func decodesMultiBucketRateLimitsAndResetCredits() throws {
    let fixture = """
    {
      "id": 2,
      "result": {
        "rateLimits": {
          "limitId": "codex",
          "limitName": null,
          "primary": {
            "usedPercent": 62,
            "windowDurationMins": 300,
            "resetsAt": 2000000000
          },
          "secondary": null,
          "planType": "plus"
        },
        "rateLimitsByLimitId": {
          "codex": {
            "limitId": "codex",
            "limitName": null,
            "primary": {
              "usedPercent": 62,
              "windowDurationMins": 300,
              "resetsAt": 2000000000
            },
            "secondary": {
              "usedPercent": 18,
              "windowDurationMins": 10080,
              "resetsAt": 2000500000
            },
            "planType": "plus"
          }
        },
        "rateLimitResetCredits": {
          "availableCount": 2,
          "credits": [
            {
              "id": "credit-1",
              "status": "available",
              "grantedAt": 1900000000,
              "expiresAt": 2000600000,
              "title": "Full reset",
              "description": "Test"
            }
          ]
        }
      }
    }
    """

    let fetchedAt = Date(timeIntervalSince1970: 1_900_000_000)
    let snapshot = try CodexAppServerClient.decodeSnapshotEnvelope(
        Data(fixture.utf8),
        fetchedAt: fetchedAt
    )

    #expect(snapshot.buckets.count == 2)
    #expect(snapshot.buckets[0].remainingPercent == 38)
    #expect(snapshot.buckets[1].remainingPercent == 82)
    #expect(snapshot.resetCredits.availableCount == 2)
    #expect(snapshot.resetCredits.credits.first?.id == "credit-1")
    #expect(snapshot.planType == "plus")
}

@Test func fallsBackToLegacyRateLimitSnapshot() throws {
    let fixture = """
    {
      "id": 2,
      "result": {
        "rateLimits": {
          "limitId": "codex",
          "limitName": null,
          "primary": {
            "usedPercent": 2,
            "windowDurationMins": 10080,
            "resetsAt": null
          },
          "secondary": null,
          "planType": "pro"
        },
        "rateLimitsByLimitId": null,
        "rateLimitResetCredits": {
          "availableCount": 3,
          "credits": null
        }
      }
    }
    """

    let snapshot = try CodexAppServerClient.decodeSnapshotEnvelope(
        Data(fixture.utf8),
        fetchedAt: .now
    )
    #expect(snapshot.buckets.count == 1)
    #expect(snapshot.buckets[0].remainingPercent == 98)
    #expect(snapshot.resetCredits.availableCount == 3)
    #expect(snapshot.resetCredits.credits.isEmpty)
}

@Test(arguments: [
    ("reset", ResetOutcome.reset),
    ("nothingToReset", ResetOutcome.nothingToReset),
    ("noCredit", ResetOutcome.noCredit),
    ("alreadyRedeemed", ResetOutcome.alreadyRedeemed)
])
func decodesEveryResetOutcome(raw: String, expected: ResetOutcome) throws {
    let fixture = #"{"id":3,"result":{"outcome":"\#(raw)"}}"#
    #expect(try CodexAppServerClient.decodeResetEnvelope(Data(fixture.utf8)) == expected)
}

@Test func surfacesRPCError() {
    let fixture = #"{"id":2,"error":{"code":-32601,"message":"method not found"}}"#
    #expect(throws: CodexClientError.self) {
        try CodexAppServerClient.decodeSnapshotEnvelope(Data(fixture.utf8), fetchedAt: .now)
    }
}
