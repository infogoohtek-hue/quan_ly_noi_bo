
import SwiftUI
import TradeCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingName = false
    @State private var confirmDemo = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Button {
                    editingName = true
                } label: {
                    LabeledContent("Người thao tác", value: store.ledger.actor)
                }
                .foregroundStyle(.primary)
            } footer: {
                Text("Tên này được lưu cùng các thao tác trên thiết bị.")
            }
            Section("Dữ liệu") {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Sao lưu và khôi phục", systemImage: "externaldrive")
                }
                NavigationLink {
                    AuditView()
                } label: {
                    Label("Lịch sử thao tác", systemImage: "clock.arrow.circlepath")
                }
            }
            Section {
                Button(store.ledger.hasDemoData ? "Đã nạp dữ liệu mẫu" : "Thêm dữ liệu mẫu", systemImage: "play.rectangle") {
                    confirmDemo = true
                }
                .disabled(store.ledger.hasDemoData)
            } header: {
                Text("Quay giới thiệu app")
            } footer: {
                Text("Thêm 3 hàng song ngữ, đối tác, quỹ, hóa đơn mua bán và phiếu kho vào sổ hiện tại. Các chứng từ có ghi chú dữ liệu mẫu và được tính vào báo cáo. Có 2 hóa đơn mua chờ xử lý để quay thao tác.")
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingName) { ActorEditor(name: store.ledger.actor) }
        .confirmationDialog("Thêm dữ liệu mẫu vào sổ hiện tại?", isPresented: $confirmDemo, titleVisibility: .visible) {
            Button("Thêm dữ liệu mẫu") {
                do { try store.apply { try $0.loadDemoData() } }
                catch { self.error = error.localizedDescription }
            }
        } message: {
            Text("Số liệu mẫu sẽ xuất hiện trong tồn kho, công nợ và báo cáo lợi nhuận.")
        }
        .errorNotice($error)
    }
}

private struct ActorEditor: View {
    @EnvironmentObject private var store: AppStore
    @State var name: String

    var body: some View {
        EditorScreen("Người thao tác", save: { try store.apply { try $0.setActor(name) } }) {
            TextField("Họ và tên", text: $name)
        }
    }
}

private struct AuditView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var limit = 100

    var body: some View {
        let key = BusinessFormat.searchKey(query)
        let entries = store.ledger.audit.reversed().filter {
            key.isEmpty || BusinessFormat.searchKey([$0.subject, $0.actor, $0.action, $0.reason].joined(separator: " ")).contains(key)
        }
        List {
            if entries.isEmpty {
                EmptyState(title: "Chưa có thao tác phù hợp", icon: "clock.arrow.circlepath", detail: "Lịch sử lưu người thao tác, thời gian và lý do hủy.")
            } else {
                ForEach(entries.prefix(limit)) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        EntryRow(title: entry.action, subtitle: "\(entry.subject) · \(entry.actor)")
                        Text(Theme.dateTime(entry.at)).font(.caption).foregroundStyle(.secondary)
                        if !entry.reason.isEmpty { Text(entry.reason).font(.subheadline) }
                    }
                    .padding(.vertical, 3)
                }
                if entries.count > limit {
                    Button("Xem thêm") { limit += 100 }
                }
            }
        }
        .navigationTitle("Lịch sử thao tác")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Tìm theo người, chứng từ hoặc lý do")
        .onChange(of: query) { _, _ in limit = 100 }
    }
}

struct BackupView: View {
    @EnvironmentObject private var store: AppStore
    @State private var exportPassword = ""
    @State private var repeatedPassword = ""
    @State private var importPassword = ""
    @State private var exportFile: BackupFile?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var busy = false
    @State private var error: String?
    @State private var status = ""

    var body: some View {
        Form {
            Section {
                SecureField("Mật khẩu sao lưu", text: $exportPassword).textContentType(.newPassword)
                SecureField("Nhập lại mật khẩu", text: $repeatedPassword).textContentType(.newPassword)
                Button("Xuất bản sao mã hóa", systemImage: "square.and.arrow.up", action: export)
                    .disabled(busy || exportPassword.count < 12 || exportPassword != repeatedPassword)
            } header: {
                Text("Sao lưu")
            } footer: {
                Text("Dùng mật khẩu từ 12 ký tự. Bạn sẽ cần mật khẩu này khi khôi phục. Chọn vị trí lưu được công ty cho phép trong ứng dụng Tệp.")
            }

            Section {
                if store.canRestore {
                    SecureField("Mật khẩu của bản sao", text: $importPassword)
                    Button("Chọn tệp khôi phục", systemImage: "arrow.down.doc") { isImporting = true }
                        .disabled(busy || importPassword.isEmpty)
                } else {
                    Text("Khôi phục trên bản cài đặt chưa có hồ sơ nghiệp vụ.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Khôi phục")
            } footer: {
                Text("Nếu cần chuyển máy, xuất tệp trước và giữ một bản sao tại vị trí lưu được phép.")
            }

            if busy { ProgressView("Đang xử lý…") }
            if !status.isEmpty { Label(status, systemImage: "checkmark.circle").foregroundStyle(Theme.brand) }
        }
        .navigationTitle("Sao lưu và khôi phục")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $isExporting, document: exportFile, contentTypes: [.tradeBackup],
                      defaultFilename: "So-Xuat-Nhap") { result in
            exportFile = nil
            switch result {
            case .success: status = "Đã xuất bản sao."
            case .failure(let error): self.error = error.localizedDescription
            }
        } onCancellation: {
            exportFile = nil
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.tradeBackup]) { result in
            switch result {
            case .success(let url): restore(url)
            case .failure(let error): self.error = error.localizedDescription
            }
        }
        .errorNotice($error)
    }

    private func export() {
        let snapshot = LedgerSnapshot(ledger: store.ledger)
        let password = exportPassword
        busy = true
        status = ""
        Task {
            defer { busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try BackupEncryption.encrypt(snapshot, password: password)
                }.value
                exportFile = BackupFile(data: data)
                exportPassword = ""
                repeatedPassword = ""
                isExporting = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func restore(_ url: URL) {
        let password = importPassword
        busy = true
        status = ""
        Task {
            defer { busy = false }
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try BackupEncryption.decrypt(BackupFile.read(from: url), password: password)
                }.value
                try store.restore(snapshot)
                importPassword = ""
                status = "Đã khôi phục dữ liệu."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
