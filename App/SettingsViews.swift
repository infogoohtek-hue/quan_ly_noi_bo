
import SwiftUI
import TradeCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingName = false
    @State private var confirmDemo = false
    @State private var error: String?
    @State private var showCurrencyMigration = false

    var body: some View {
        List {
            Section("Tiền tệ") {
                LabeledContent("Tiền hạch toán", value: store.ledger.baseCurrency)
                if store.ledger.baseCurrency == "VND" && !store.viewingOriginalVND {
                    Button("Chuyển dữ liệu sang CNY", systemImage: "arrow.triangle.2.circlepath") { showCurrencyMigration = true }
                }
                if store.hasOriginalVND {
                    Button(store.viewingOriginalVND ? "Quay về sổ CNY hiện tại" : "Xem sổ VND gốc (chỉ đọc)") {
                        do { try store.showOriginalVND(!store.viewingOriginalVND) }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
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
        .sheet(isPresented: $showCurrencyMigration) { CurrencyMigrationView() }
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

struct CurrencyMigrationView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var rateText = ""
    @State private var candidate: Ledger?
    @State private var confirm = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("1 CNY = (VND)") {
                        TextField("Nhập tỷ giá thực tế", text: $rateText).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    .onChange(of: rateText) { _, _ in candidate = nil }
                    Text("Đổi giá VND, số dư quỹ và thu chi sang CNY. Giữ giá gốc CNY/USD; quy tỷ giá USD về CNY và tính lại FIFO. Tiền CNY làm tròn 2 số lẻ. Nếu bảng giá đã có CNY, ưu tiên giá CNY gốc.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Kiểm tra và xem trước") {
                        do {
                            guard let rate = BusinessFormat.parseDecimal(rateText) else { throw BusinessError("Nhập tỷ giá hợp lệ.") }
                            candidate = try store.ledger.convertedToCNY(vndPerCNY: rate)
                        } catch { candidate = nil; self.error = error.localizedDescription }
                    }
                } header: { Text("Chuyển sổ VND sang CNY") }
                Section {
                    NavigationLink("Xuất sao lưu có mật khẩu trước khi chuyển") { BackupView() }
                    Text("App giữ bản VND gốc trên máy để bạn xem lại và xuất sao lưu sau khi chuyển. Các chứng từ giữ số hiệu, ngày và trạng thái.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let candidate {
                    Section("Kết quả sau chuyển") {
                        LabeledContent("Đơn hàng", value: String(candidate.orders.count))
                        LabeledContent("Hóa đơn", value: String(candidate.invoices.count))
                        LabeledContent("Phiếu kho", value: String(candidate.stock.count))
                        ForEach(candidate.funds) { fund in
                            LabeledContent(fund.name, value: Theme.money(candidate.fundBalance(fund.id), currency: fund.currency))
                        }
                        ForEach(candidate.partners) { partner in
                            LabeledContent(partner.name, value: Theme.money(candidate.debt(for: partner.id), currency: "CNY"))
                        }
                        Button("Xác nhận chuyển sang CNY") { confirm = true }
                    }
                }
            }
            .navigationTitle("Chuyển tiền tệ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .confirmationDialog("Áp dụng tỷ giá đã nhập và chuyển sổ sang CNY?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Chuyển sang CNY") {
                    do {
                        guard let rate = BusinessFormat.parseDecimal(rateText), candidate != nil else { throw BusinessError("Kiểm tra dữ liệu trước khi chuyển.") }
                        try store.convertToCNY(vndPerCNY: rate)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
            }
            .errorNotice($error)
        }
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
