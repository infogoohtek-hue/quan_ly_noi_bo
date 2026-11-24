
import CryptoKit
import Foundation
import Security
import SwiftData
import SwiftUI
import TradeCore
import UserNotifications

@Model
final class LedgerRecord {
    var contents: Data
    var contentsBeforeCNY: Data?

    init(contents: Data) {
        self.contents = contents
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var ledger = Ledger()
    @Published private(set) var isReady = false
    @Published private(set) var storageError: String?
    @Published private(set) var reminderStatus: ReminderStatus = .unknown
    @Published private(set) var viewingOriginalVND = false
    var hasOriginalVND: Bool { record?.contentsBeforeCNY != nil }

    private var container: ModelContainer?
    private var record: LedgerRecord?
    private var reminderWork: Task<Void, Never>?

    enum ReminderStatus: Equatable {
        case unknown, disabled, enabled, limited, failed
    }

    func load() {
        guard !isReady else { return }
        do {
            var directory = URL.applicationSupportDirectory.appending(path: "SoXuatNhap", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var resource = URLResourceValues()
            resource.isExcludedFromBackup = true
            try directory.setResourceValues(resource)
            let config = ModelConfiguration(url: directory.appending(path: "Ledger.store"), cloudKitDatabase: .none)
            let container = try ModelContainer(for: LedgerRecord.self, configurations: config)
            container.mainContext.autosaveEnabled = false
            var query = FetchDescriptor<LedgerRecord>()
            query.fetchLimit = 2
            let records = try container.mainContext.fetch(query)
            guard records.count <= 1 else { throw BusinessError("Kho dữ liệu có nhiều bản ghi gốc.") }
            if let stored = records.first {
                ledger = try LedgerSnapshot.read(DeviceStoreEncryption.open(stored.contents)).ledger
            }
            record = records.first
            self.container = container
            storageError = nil
            isReady = true
            refreshReminders()
        } catch {
            storageError = error.localizedDescription
        }
    }

    func apply(_ change: (inout Ledger) throws -> Void) throws {
        guard ledger.baseCurrency == "CNY" && !viewingOriginalVND else {
            throw BusinessError("Sổ VND được giữ để đối chiếu. Hãy chuyển sang CNY trong Cài đặt trước khi thêm hoặc sửa dữ liệu.")
        }
        var next = ledger
        try change(&next)
        try persist(next)
    }

    func convertToCNY(vndPerCNY rate: Decimal) throws {
        guard !viewingOriginalVND else { throw BusinessError("Hãy quay về sổ hiện tại trước khi chuyển đổi.") }
        let next = try ledger.convertedToCNY(vndPerCNY: rate)
        try persist(next, preservingOriginal: true)
    }

    func showOriginalVND(_ original: Bool) throws {
        guard let record else { throw BusinessError("Không có bản dữ liệu gốc.") }
        let selected: Data? = original ? record.contentsBeforeCNY : record.contents
        guard let data = selected else {
            throw BusinessError("Không có bản dữ liệu gốc.")
        }
        ledger = try LedgerSnapshot.read(DeviceStoreEncryption.open(data)).ledger
        viewingOriginalVND = original
    }

    private func persist(_ next: Ledger, preservingOriginal: Bool = false) throws {
        guard let container else { throw BusinessError("Kho dữ liệu chưa sẵn sàng.") }
        try next.validateStorage()
        let snapshot = try JSONEncoder().encode(LedgerSnapshot(ledger: next))
        let data = try DeviceStoreEncryption.seal(snapshot, createKey: record == nil)
        let context = container.mainContext
        let target = record ?? LedgerRecord(contents: data)
        if preservingOriginal {
            guard target.contentsBeforeCNY == nil else { throw BusinessError("Đã có bản gốc trước chuyển đổi.") }
            target.contentsBeforeCNY = target.contents
        }
        if record == nil { context.insert(target) }
        else { target.contents = data }
        do {
            try context.save()
            record = target
            ledger = next
        } catch {
            context.rollback()
            throw error
        }
    }

    var canRestore: Bool {
        ledger.products.isEmpty && ledger.partners.isEmpty && ledger.funds.isEmpty &&
            ledger.orders.isEmpty && ledger.invoices.isEmpty && ledger.stock.isEmpty && ledger.cash.isEmpty && ledger.notes.isEmpty
    }

    func restore(_ snapshot: LedgerSnapshot) throws {
        guard !viewingOriginalVND else { throw BusinessError("Quay về sổ CNY hiện tại trước khi khôi phục.") }
        guard canRestore else { throw BusinessError("Chỉ khôi phục vào ứng dụng chưa có dữ liệu nghiệp vụ.") }
        var next = snapshot.ledger
        next.recordRestore()
        try persist(next)
        refreshReminders()
    }

    func refreshReminders(requestPermission: Bool = false) {
        guard isReady && !viewingOriginalVND else { return }
        let previous = reminderWork
        reminderWork = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            reminderStatus = await reconcileReminders(requestPermission: requestPermission)
        }
    }

    private func reconcileReminders(requestPermission: Bool) async -> ReminderStatus {
        let center = UNUserNotificationCenter.current()
        var permission = await center.notificationSettings().authorizationStatus
        if permission == .notDetermined && requestPermission {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                permission = await center.notificationSettings().authorizationStatus
            } catch {
                return .failed
            }
        }

        let prefix = "soxnk.work."
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        guard [.authorized, .provisional, .ephemeral].contains(permission) else {
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier))
            return .disabled
        }

        let now = Date.now
        let future = ledger.notes.compactMap { note -> (id: String, due: Date)? in
            guard note.archivedAt == nil, note.completedAt == nil, let due = note.due, due > now else { return nil }
            return (prefix + note.id.uuidString, due)
        }.sorted { $0.due == $1.due ? $0.id < $1.id : $0.due < $1.due }
        let scheduled = Array(future.prefix(60))
        let current = Dictionary(uniqueKeysWithValues: scheduled.map { ($0.id, $0.due) })
        let removed = pending.filter { current[$0.identifier] == nil }
        center.removePendingNotificationRequests(withIdentifiers: removed.map(\.identifier))
        let retained = Set(pending.compactMap { request -> String? in
            guard let date = current[request.identifier],
                  (request.content.userInfo["due"] as? Double) == date.timeIntervalSince1970 else { return nil }
            return request.identifier
        })
        var hasFailure = false
        for entry in scheduled where !retained.contains(entry.id) {
            let interval = entry.due.timeIntervalSinceNow
            guard interval > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Sổ Xuất Nhập"
            content.body = "Bạn có một công việc đến hạn."
            content.sound = .default
            content.userInfo = ["due": entry.due.timeIntervalSince1970]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, interval), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: entry.id, content: content, trigger: trigger))
            } catch {
                hasFailure = true
            }
        }
        if hasFailure { return .failed }
        return scheduled.count < future.count ? .limited : .enabled
    }
}

private enum DeviceStoreEncryption {
    private static let service = (Bundle.main.bundleIdentifier ?? "vn.soxuatnhap.app") + ".ledger"
    private static let account = "device-storage-v1"

    static func seal(_ contents: Data, createKey: Bool) throws -> Data {
        let sealed = try AES.GCM.seal(contents, using: key(createIfMissing: createKey))
        guard let data = sealed.combined else { throw BusinessError("Không mã hóa được kho dữ liệu.") }
        return data
    }

    static func open(_ contents: Data) throws -> Data {
        let key = try key(createIfMissing: false)
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: contents), using: key)
        } catch {
            throw BusinessError("Không giải mã được kho dữ liệu. Kiểm tra bản sao đã xuất trước khi cài lại ứng dụng.")
        }
    }

    private static func key(createIfMissing: Bool) throws -> SymmetricKey {
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
        var lookup = identity
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecSuccess, let bytes = result as? Data, bytes.count == 32 {
            return SymmetricKey(data: bytes)
        }
        if status == errSecItemNotFound {
            guard createIfMissing else {
                throw BusinessError("Khóa dữ liệu chỉ có trên iPhone tạo sổ. Hãy dùng tệp sao lưu đã xuất để chuyển máy.")
            }
            let generated = SymmetricKey(size: .bits256)
            var item = identity
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            item[kSecValueData as String] = generated.withUnsafeBytes { Data($0) }
            let inserted = SecItemAdd(item as CFDictionary, nil)
            if inserted == errSecDuplicateItem { return try key(createIfMissing: false) }
            guard inserted == errSecSuccess else { throw BusinessError("Không lưu được khóa dữ liệu vào Keychain.") }
            return generated
        }
        throw BusinessError("Không đọc được khóa dữ liệu. Mở khóa iPhone rồi thử lại.")
    }
}
