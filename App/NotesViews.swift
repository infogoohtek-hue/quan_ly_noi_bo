
import SwiftUI
import TradeCore
import UIKit
import UserNotifications

struct NotesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var edit: WorkNote?
    @State private var archive: WorkNote?
    @State private var error: String?
    @State private var search = ""

    var body: some View {
        let key = BusinessFormat.searchKey(search)
        let notes = store.ledger.notes.filter {
            $0.archivedAt == nil && (key.isEmpty || BusinessFormat.searchKey($0.title + " " + $0.detail).contains(key))
        }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        List {
            if store.reminderStatus == .disabled {
                Section {
                    Button("Bật thông báo nhắc việc", systemImage: "bell.badge") {
                        Task {
                            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                            if status == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                                await UIApplication.shared.open(url)
                            } else {
                                store.refreshReminders(requestPermission: true)
                            }
                        }
                    }
                } footer: {
                    Text("iPhone cần cấp quyền thông báo để gửi lời nhắc đến hạn.")
                }
            } else if store.reminderStatus == .limited || store.reminderStatus == .failed {
                Section {
                    Button("Kiểm tra lại lịch nhắc", systemImage: "bell") { store.refreshReminders() }
                } footer: {
                    Text(store.reminderStatus == .limited
                         ? "Ứng dụng lên lịch 60 lời nhắc gần nhất. Mở lại ứng dụng để cập nhật các lịch còn lại."
                         : "Có lời nhắc chưa được đăng ký với iPhone.")
                }
            }

            if notes.isEmpty {
                EmptyState(title: search.isEmpty ? "Chưa có công việc" : "Không tìm thấy công việc", icon: "checklist",
                           detail: search.isEmpty ? "Thêm ghi chú và đặt thời điểm nhắc nếu cần." : "Thử tìm theo tiêu đề hoặc nội dung.",
                           actionTitle: search.isEmpty ? "Thêm công việc" : nil, action: { edit = WorkNote() })
            } else {
                noteSection("Đang làm", notes.filter { $0.completedAt == nil })
                noteSection("Đã hoàn thành", notes.filter { $0.completedAt != nil })
            }
        }
        .navigationTitle("Công việc")
        .searchable(text: $search, prompt: "Tìm công việc")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Thêm công việc", systemImage: "plus") { edit = WorkNote() }.labelStyle(.iconOnly)
            }
        }
        .sheet(item: $edit) { NoteEditor(note: $0) }
        .sheet(item: $archive) { note in
            ReasonEditor(heading: "Lưu trữ công việc", explanation: "Công việc và các lần chỉnh sửa được giữ trong lịch sử.") { reason in
                try store.apply { try $0.archiveNote(note.id, reason: reason) }
                store.refreshReminders()
            }
        }
        .errorNotice($error)
    }

    @ViewBuilder
    private func noteSection(_ title: String, _ notes: [WorkNote]) -> some View {
        if !notes.isEmpty {
            Section(title) {
                ForEach(notes) { note in
                    HStack(spacing: 10) {
                        Button {
                            do {
                                try store.apply { try $0.toggleNote(note.id) }
                                store.refreshReminders()
                            } catch {
                                self.error = error.localizedDescription
                            }
                        } label: {
                            Image(systemName: note.completedAt == nil ? "circle" : "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.brand)
                                .frame(width: 36, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(note.completedAt == nil ? "Đánh dấu hoàn thành" : "Mở lại")
                        Button {
                            edit = note
                        } label: {
                            EntryRow(title: note.title, subtitle: subtitle(note))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Lưu trữ", systemImage: "archivebox") { archive = note }
                            .tint(.orange)
                    }
                }
            }
        }
    }

    private func subtitle(_ note: WorkNote) -> String {
        guard let due = note.due else { return note.detail }
        if note.completedAt == nil && due <= .now { return "Quá hạn · " + Theme.dateTime(due) }
        return "Nhắc lúc " + Theme.dateTime(due)
    }
}

struct NoteEditor: View {
    @EnvironmentObject private var store: AppStore
    @State private var note: WorkNote
    @State private var hasReminder: Bool
    @State private var due: Date

    init(note: WorkNote) {
        _note = State(initialValue: note)
        _hasReminder = State(initialValue: note.due != nil)
        _due = State(initialValue: note.due ?? .now.addingTimeInterval(3600))
    }

    var body: some View {
        let exists = store.ledger.notes.contains { $0.id == note.id }
        EditorScreen(exists ? "Sửa công việc" : "Thêm công việc", save: save) {
            Section("Nội dung") {
                TextField("Tiêu đề", text: $note.title)
                TextField("Ghi chú", text: $note.detail, axis: .vertical)
                    .lineLimit(3...8)
            }
            Section("Nhắc việc") {
                Toggle("Đặt lịch nhắc", isOn: $hasReminder)
                if hasReminder { DatePicker("Thời điểm", selection: $due) }
            }
        }
    }

    private func save() throws {
        var updated = note
        if hasReminder {
            if due <= .now && due != note.due { throw BusinessError("Chọn thời điểm nhắc trong tương lai.") }
            updated.due = due
        } else {
            updated.due = nil
        }
        try store.apply { try $0.saveNote(updated) }
        store.refreshReminders(requestPermission: hasReminder && updated.completedAt == nil)
    }
}
