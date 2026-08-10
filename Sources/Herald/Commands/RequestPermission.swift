import ArgumentParser
import Foundation
import UserNotifications

enum NotificationAuthorizationStatus: String, Codable, Sendable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral
    case unknown

    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .denied:
            self = .denied
        case .authorized:
            self = .authorized
        case .provisional:
            self = .provisional
        case .ephemeral:
            self = .ephemeral
        @unknown default:
            self = .unknown
        }
    }
}

protocol NotificationAuthorizationRequesting: Sendable {
    func authorizationStatus() async -> NotificationAuthorizationStatus
    func requestAuthorization() async throws -> Bool
}

struct SystemNotificationAuthorizationRequester: @unchecked Sendable, NotificationAuthorizationRequesting {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        NotificationAuthorizationStatus(await center.notificationSettings().authorizationStatus)
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
}

struct PermissionRequestResult: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case granted
        case denied
        case error
    }

    let status: Status
    let previousStatus: NotificationAuthorizationStatus
    let error: String?

    var processExitCode: Int32 {
        status == .granted ? 0 : 2
    }

    enum CodingKeys: String, CodingKey {
        case status
        case previousStatus = "previous_status"
        case error
    }
}

enum PermissionRequestFormattingError: Error {
    case invalidUTF8
}

struct RequestPermission: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "request-permission",
        abstract: "Trigger the macOS notification permission prompt."
    )

    @Flag(name: .long, help: "Output structured JSON.")
    var json: Bool = false

    func run() async throws {
        let result = await Self.request(using: SystemNotificationAuthorizationRequester())
        print(try Self.format(result, asJSON: json))

        if result.processExitCode != 0 {
            throw ExitCode(result.processExitCode)
        }
    }

    static func request(using requester: any NotificationAuthorizationRequesting) async -> PermissionRequestResult {
        let previousStatus = await requester.authorizationStatus()

        do {
            let granted = try await requester.requestAuthorization()
            return PermissionRequestResult(
                status: granted ? .granted : .denied,
                previousStatus: previousStatus,
                error: nil
            )
        } catch {
            return PermissionRequestResult(
                status: .error,
                previousStatus: previousStatus,
                error: error.localizedDescription
            )
        }
    }

    static func format(_ result: PermissionRequestResult, asJSON: Bool) throws -> String {
        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(result)
            guard let output = String(bytes: data, encoding: .utf8) else {
                throw PermissionRequestFormattingError.invalidUTF8
            }
            return output
        }

        if let error = result.error {
            return "Authorization error: \(error)"
        }
        return "Authorization status: \(result.status.rawValue)"
    }
}
