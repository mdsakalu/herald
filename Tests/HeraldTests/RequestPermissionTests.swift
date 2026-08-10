import Foundation
import Testing

@testable import Herald

@Suite("Request permission")
struct RequestPermissionTests {
    private enum Behavior: Sendable {
        case grant
        case deny
        case fail
    }

    private struct StubError: LocalizedError {
        var errorDescription: String? { "authorization unavailable" }
    }

    private struct StubRequester: NotificationAuthorizationRequesting {
        let previousStatus: NotificationAuthorizationStatus
        let behavior: Behavior

        func authorizationStatus() async -> NotificationAuthorizationStatus {
            previousStatus
        }

        func requestAuthorization() async throws -> Bool {
            switch behavior {
            case .grant:
                return true
            case .deny:
                return false
            case .fail:
                throw StubError()
            }
        }
    }

    @Test("Granted authorization succeeds")
    func granted() async {
        let result = await RequestPermission.request(using: StubRequester(
            previousStatus: .notDetermined,
            behavior: .grant
        ))

        #expect(result == PermissionRequestResult(
            status: .granted,
            previousStatus: .notDetermined,
            error: nil
        ))
        #expect(result.processExitCode == 0)
    }

    @Test("Denied authorization fails")
    func denied() async {
        let result = await RequestPermission.request(using: StubRequester(
            previousStatus: .denied,
            behavior: .deny
        ))

        #expect(result == PermissionRequestResult(
            status: .denied,
            previousStatus: .denied,
            error: nil
        ))
        #expect(result.processExitCode == 2)
    }

    @Test("Authorization errors fail with their message")
    func error() async {
        let result = await RequestPermission.request(using: StubRequester(
            previousStatus: .notDetermined,
            behavior: .fail
        ))

        #expect(result == PermissionRequestResult(
            status: .error,
            previousStatus: .notDetermined,
            error: "authorization unavailable"
        ))
        #expect(result.processExitCode == 2)
    }

    @Test("JSON output uses stable status names")
    func jsonOutput() throws {
        let result = PermissionRequestResult(
            status: .denied,
            previousStatus: .notDetermined,
            error: nil
        )
        let output = try RequestPermission.format(result, asJSON: true)
        let data = try #require(output.data(using: .utf8))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])

        #expect(json["status"] == "denied")
        #expect(json["previous_status"] == "notDetermined")
        #expect(json["error"] == nil)
    }

    @Test("Plain output includes authorization errors")
    func plainErrorOutput() throws {
        let result = PermissionRequestResult(
            status: .error,
            previousStatus: .authorized,
            error: "authorization unavailable"
        )

        #expect(try RequestPermission.format(result, asJSON: false) ==
            "Authorization error: authorization unavailable")
    }
}
