import ArgumentParser
import Foundation
import UniformTypeIdentifiers
import UserNotifications

struct NotificationConfig: Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let body: String
    let actions: [String]
    let onClickAction: NotificationClickAction?
    let replyPlaceholder: String?
    let timeout: Int
    let soundName: String?
    let imagePath: String?
    let threadID: String?
    let level: InterruptionLevelOption
    let relevance: Double?
    let badge: Int?

    var isInteractive: Bool {
        !actions.isEmpty || replyPlaceholder != nil
    }
}

final class NotificationManager: @unchecked Sendable {
    private let center = UNUserNotificationCenter.current()
    private let runtime: NotificationRuntime
    static let supportedAttachmentTypes: [String: UTType] = [
        "bmp": .bmp,
        "heic": .heic,
        "heif": .heif,
        "jpeg": .jpeg,
        "jpg": .jpeg,
        "png": .png,
        "tif": .tiff,
        "tiff": .tiff,
    ]

    init(runtime: NotificationRuntime = .shared) {
        self.runtime = runtime
        runtime.installDelegate()
    }

    func send(config: NotificationConfig) async throws {
        try await authorize()

        let categoryID = registerCategory(actions: config.actions, replyPlaceholder: config.replyPlaceholder)
        let content = try buildContent(config: config, categoryID: categoryID)

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let request = UNNotificationRequest(identifier: config.id, content: content, trigger: trigger)
        try await center.add(request)
    }

    func sendAndWait(config: NotificationConfig) async throws -> NotificationResponse {
        try await authorize()

        let categoryID = registerCategory(actions: config.actions, replyPlaceholder: config.replyPlaceholder)
        let content = try buildContent(config: config, categoryID: categoryID)

        // Set up delegate BEFORE adding the request (per Apple docs:
        // "assign your delegate object before performing any tasks that might interact with that delegate")
        let resumeOnce = ResumeOnce()
        let response: NotificationResponse = await withCheckedContinuation { continuation in
            self.runtime.beginInteractiveSession(
                id: config.id,
                resumeOnce: resumeOnce,
                continuation: continuation,
                actionLabels: config.actions,
                deliveredAt: nil
            )

            // Schedule the notification after delegate is set
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
            let request = UNNotificationRequest(identifier: config.id, content: content, trigger: trigger)
            center.add(request) { error in
                if let error {
                    self.runtime.finishInteractiveSession(with: NotificationResponse(
                        id: config.id,
                        activationType: .closed,
                        activationValue: nil,
                        activationValueIndex: nil,
                        deliveredAt: nil,
                        activationAt: Date(),
                        userText: "Error: \(error.localizedDescription)"
                    ))
                }
            }

            if config.timeout > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(config.timeout)) {
                    self.center.removeDeliveredNotifications(withIdentifiers: [config.id])
                    self.center.removePendingNotificationRequests(withIdentifiers: [config.id])
                    self.runtime.finishInteractiveSession(with: NotificationResponse(
                        id: config.id,
                        activationType: .timeout,
                        activationValue: nil,
                        activationValueIndex: nil,
                        deliveredAt: nil,
                        activationAt: Date(),
                        userText: nil
                    ))
                }
            }
        }

        return response
    }

    func removeNotifications(ids: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func removeAllNotifications() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    func getDeliveredNotifications() async -> [UNNotification] {
        await center.deliveredNotifications()
    }

    func getPendingNotifications() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
    }

    // MARK: - Private

    private func authorize() async throws {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if !granted {
                writeStderr("Notification permission denied. Enable in System Settings > Notifications > Herald.\n")
                throw ExitCode(2)
            }
        } catch let error as ExitCode {
            throw error
        } catch {
            writeStderr("Authorization error: \(error.localizedDescription)\n")
            let settings = await center.notificationSettings()
            writeStderr("Authorization status: \(settings.authorizationStatus.rawValue)\n")
            writeStderr("Hint: Open System Settings > Notifications and enable notifications for Herald.\n")
            throw ExitCode(2)
        }
    }

    private func buildContent(
        config: NotificationConfig,
        categoryID: String
    ) throws -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = config.title
        content.body = config.body
        content.categoryIdentifier = categoryID

        if let subtitle = config.subtitle { content.subtitle = subtitle }
        if let threadID = config.threadID { content.threadIdentifier = threadID }
        if let relevance = config.relevance { content.relevanceScore = max(0.0, min(1.0, relevance)) }
        if let badge = config.badge { content.badge = NSNumber(value: badge) }

        if let soundName = config.soundName {
            content.sound = resolveSound(soundName)
        }

        content.interruptionLevel = config.level.unLevel
        content.userInfo = config.onClickAction?.userInfo ?? [:]

        if let imagePath = config.imagePath {
            content.attachments = [try createAttachment(from: imagePath)]
        }

        return content
    }

    /// Resolve sound specification.
    ///
    /// Formats:
    ///   - "none" — no sound
    ///   - "default" — system default
    ///   - "critical" — default critical sound (bypasses DND/mute)
    ///   - "critical:0.8" — critical with volume (0.0-1.0)
    ///   - "critical:Glass" — named critical sound
    ///   - "critical:Glass:0.5" — named critical sound with volume
    ///   - "Glass" — named system sound from Library/Sounds
    private func resolveSound(_ spec: String) -> UNNotificationSound? {
        let lower = spec.lowercased()

        if lower == "none" { return nil }
        if lower == "default" { return .default }
        if lower == "critical" { return .defaultCritical }

        if lower.hasPrefix("critical:") {
            let rest = String(spec.dropFirst("critical:".count))
            if let volume = Float(rest) {
                return UNNotificationSound.defaultCriticalSound(withAudioVolume: max(0.0, min(1.0, volume)))
            }
            let parts = rest.split(separator: ":", maxSplits: 1)
            let name = UNNotificationSoundName(rawValue: String(parts[0]))
            if parts.count > 1, let volume = Float(parts[1]) {
                return .criticalSoundNamed(name, withAudioVolume: max(0.0, min(1.0, volume)))
            }
            return .criticalSoundNamed(name)
        }

        return UNNotificationSound(named: UNNotificationSoundName(rawValue: spec))
    }

    private func registerCategory(actions: [String], replyPlaceholder: String?) -> String {
        var notificationActions: [UNNotificationAction] = []

        if let replyPlaceholder {
            notificationActions.append(UNTextInputNotificationAction(
                identifier: "__reply__",
                title: "Reply",
                options: [],
                textInputButtonTitle: "Send",
                textInputPlaceholder: replyPlaceholder
            ))
        }

        for label in actions {
            notificationActions.append(UNNotificationAction(identifier: label, title: label, options: []))
        }

        let categoryID = notificationActions.isEmpty
            ? "herald.default"
            : "herald.\(notificationActions.map(\.identifier).joined(separator: "+"))"

        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: notificationActions,
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])

        return categoryID
    }

    private func createAttachment(from path: String) throws -> UNNotificationAttachment {
        let url = URL(fileURLWithPath: path)

        guard FileManager.default.fileExists(atPath: path) else {
            throw NotificationError.attachmentNotFound(path)
        }

        let typeHint = try Self.attachmentTypeHint(for: url)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("herald-attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let tempFile = tempDir.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: tempFile.path) {
            try FileManager.default.removeItem(at: tempFile)
        }
        try FileManager.default.copyItem(at: url, to: tempFile)

        let options = [UNNotificationAttachmentOptionsTypeHintKey: typeHint]

        return try UNNotificationAttachment(
            identifier: UUID().uuidString,
            url: tempFile,
            options: options
        )
    }

    static func attachmentTypeHint(for url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        guard let type = supportedAttachmentTypes[ext] else {
            throw NotificationError.unsupportedAttachmentType(url.path)
        }
        return type.identifier
    }

    private func writeStderr(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }
}

/// Thread-safe guard ensuring a CheckedContinuation is resumed exactly once.
final class ResumeOnce: @unchecked Sendable {
    private var resumed = false
    private let lock = NSLock()

    func resume(_ continuation: CheckedContinuation<NotificationResponse, Never>, returning value: NotificationResponse) {
        lock.lock()
        let shouldResume = !resumed
        if shouldResume { resumed = true }
        lock.unlock()

        if shouldResume {
            continuation.resume(returning: value)
        }
    }
}

extension InterruptionLevelOption {
    var unLevel: UNNotificationInterruptionLevel {
        switch self {
        case .passive: return .passive
        case .active: return .active
        case .timeSensitive: return .timeSensitive
        case .critical: return .critical
        }
    }
}

enum NotificationError: LocalizedError {
    case attachmentNotFound(String)
    case unsupportedAttachmentType(String)

    var errorDescription: String? {
        switch self {
        case .attachmentNotFound(let path):
            return "Attachment file not found: \(path)"
        case .unsupportedAttachmentType(let path):
            return """
                Unsupported attachment type: \(path)
                Herald supports still image attachments only: png, jpg, jpeg, heic, heif, tif, tiff, bmp.
                """
        }
    }
}
