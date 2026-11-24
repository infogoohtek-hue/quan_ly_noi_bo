
import SwiftUI
import TradeCore

struct FinanceView: View {
    private enum Grouping: String, CaseIterable, Identifiable {
        case transactions = "Thu chi", funds = "Sổ quỹ", debt = "Công nợ"
        var id: Self { self }
    }

    @EnvironmentObject private var store: AppStore
    @State private var grouping: Grouping = .transactions
    @State private var cashKind: CashKind?
    @State private var fund: Fund?
    @State private var search = ""
    @State private var showArchivedFunds = false

    var body: some View {
        List {
            Section {
                Picker("Tài chính", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            switch grouping {
            case .transactions: transactions
            case .funds: funds
            case .debt: DebtSections(query: search)
            }
        }
        .navigationTitle("Tài chính")
        .searchable(text: $search, prompt: "Tìm phiếu, đối tác hoặc quỹ")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Thêm nghiệp vụ", systemImage: "plus") {
                    Menu("Lập phiếu thu", systemImage: "arrow.down.left") {
                        cashButtons(inflow: true)
                    }
                    Menu("Lập phiếu chi", systemImage: "arrow.up.right") {
                        cashButtons(inflow: false)
                    }
                    Button("Thêm tài khoản quỹ", systemImage: "building.columns") { fund = Fund() }
                }
            }
            if grouping == .funds {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Lọc tài khoản quỹ", systemImage: "line.3.horizontal.decrease.circle") {
                        Toggle("Hiện quỹ đã ngừng sử dụng", isOn: $showArchivedFunds)
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { cashKind != nil }, set: { if !$0 { cashKind = nil } })) {
            if let cashKind { CashEditor(kind: cashKind) }
        }
        .sheet(item: $fund) { FundEditor(fund: $0) }
    }

    private func cashButtons(inflow: Bool) -> some View {
        ForEach(CashKind.allCases.filter { $0.isInflow == inflow }, id: \.self) { kind in
            Button(kind.label) { cashKind = kind }
        }
    }

    private var transactions: some View {
        let items = store.ledger.cash.filter {
            matches([$0.number, $0.partnerName ?? "", $0.fundName, $0.memo, $0.kind.label])
        }.sorted { $0.date == $1.date ? $0.number > $1.number : $0.date > $1.date }
        return Section("Chứng từ") {
            if items.isEmpty {
                EmptyState(title: search.isEmpty ? "Chưa có phiếu thu chi" : "Không tìm thấy phiếu thu chi",
                           icon: "banknote", detail: search.isEmpty ? "Tạo tài khoản quỹ rồi lập phiếu thu hoặc phiếu chi." : "Thử tìm theo số phiếu, đối tác hoặc tên quỹ.")
            }
            ForEach(items) { document in
                NavigationLink {
                    CashDetail(id: document.id)
                } label: {
                    let caption = document.cancellation == nil ? document.kind.label : "Đã hủy"
                    EntryRow(title: document.partnerName ?? document.memo, subtitle: document.number + " · " + caption,
                             value: Theme.money(document.kind.isInflow ? document.amount : -document.amount, currency: document.currency),
                             icon: document.kind.isInflow ? "arrow.down.left" : "arrow.up.right")
                }
            }
        }
    }

    private var funds: some View {
        let accounts = store.ledger.funds.filter { (showArchivedFunds || $0.archivedAt == nil) && matches([$0.name, $0.kind.label]) }
        return Section("Tài khoản quỹ") {
            if accounts.isEmpty {
                EmptyState(title: search.isEmpty ? "Chưa có tài khoản quỹ" : "Không tìm thấy quỹ", icon: "building.columns",
                           detail: search.isEmpty ? "Tạo quỹ tiền mặt hoặc tài khoản ngân hàng." : "Thử tìm theo tên quỹ.",
                           actionTitle: search.isEmpty ? "Thêm tài khoản quỹ" : nil, action: { fund = Fund() })
            }
            ForEach(accounts) { account in
                NavigationLink {
                    FundDetail(id: account.id)
                } label: {
                    EntryRow(title: account.name, subtitle: (account.archivedAt == nil ? account.kind.label : "Đã ngừng sử dụng") + " · " + account.currency,
                             value: Theme.money(store.ledger.fundBalance(account.id), currency: account.currency),
                             icon: account.kind == .cash ? "banknote" : "building.columns")
                }
            }
        }
    }

    private func matches(_ values: [String]) -> Bool {
        let key = BusinessFormat.searchKey(search)
        return key.isEmpty || values.contains { BusinessFormat.searchKey($0).contains(key) }
    }
}

struct DebtSections: View {
    var query = ""
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let balances = store.ledger.debts()
        let search = BusinessFormat.searchKey(query)
        let partners = store.ledger.partners.filter {
            balances[$0.id, default: 0] != 0 &&
            (search.isEmpty || BusinessFormat.searchKey($0.name).contains(search))
        }
        if partners.isEmpty {
            Section {
                EmptyState(title: search.isEmpty ? "Chưa có công nợ" : "Không tìm thấy công nợ",
                           icon: "person.2", detail: search.isEmpty ? "Công nợ phát sinh từ phiếu kho, trả hàng và thanh toán." : "Thử tên đối tác khác.")
            }
        }
        ForEach(TradeSide.allCases, id: \.self) { side in
            let group = partners.filter { $0.side == side }
            if !group.isEmpty {
                Section(side.partnerLabel) {
                    ForEach(group) { partner in
                        let balance = balances[partner.id, default: 0]
                        let label = balance > 0
                            ? (side == .sale ? "Phải thu" : "Phải trả")
                            : (side == .sale ? "Khách ứng trước" : "Ứng trước cho nhà cung cấp")
                        NavigationLink {
                            PartnerDetail(id: partner.id)
                        } label: {
                            EntryRow(title: partner.name, subtitle: label, value: Theme.money(abs(balance), currency: store.ledger.baseCurrency), icon: "person.crop.circle")
                        }
                    }
                }
            }
        }
    }
}

struct CashEditor: View {
    let kind: CashKind
    @EnvironmentObject private var store: AppStore
    @State private var partnerID: UUID?
    @State private var fundID: UUID?
    @State private var date = Date.now
    @State private var amount = ""
    @State private var memo = ""
    @State private var addFund = false
    @State private var addPartner = false
    @State private var rateText = ""

    var body: some View {
        let accounts = store.ledger.funds.filter { $0.archivedAt == nil }
        EditorScreen(kind.label, commitTitle: "Chốt phiếu", save: save) {
            Section("Thông tin giao dịch") {
                LabeledContent("Loại", value: kind.isInflow ? "Phiếu thu" : "Phiếu chi")
                DatePicker("Ngày giao dịch", selection: $date, in: ...Date.now, displayedComponents: .date)
                Picker("Tài khoản quỹ", selection: $fundID) {
                    Text("Chọn quỹ").tag(nil as UUID?)
                    ForEach(accounts) { Text($0.name + " · " + $0.currency).tag($0.id as UUID?) }
                }
                .onChange(of: fundID) { _, _ in rateText = ""; amount = "" }
                Button("Thêm tài khoản quỹ", systemImage: "plus") { addFund = true }
                if let side = kind.partnerSide {
                    Picker(side.partnerLabel, selection: $partnerID) {
                        Text("Chọn đối tác").tag(nil as UUID?)
                        ForEach(store.ledger.partners.filter { $0.side == side && $0.archivedAt == nil }) { partner in
                            Text(partner.name).tag(partner.id as UUID?)
                        }
                    }
                    Button("Thêm \(side.partnerLabel.lowercased())", systemImage: "plus") { addPartner = true }
                }
                let currency = accounts.first { $0.id == fundID }?.currency ?? store.ledger.baseCurrency
                LabeledContent("Số tiền \(currency)") {
                    TextField("0", text: $amount).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Số tiền \(currency)")
                }
                if currency != store.ledger.baseCurrency {
                    LabeledContent("1 \(currency) = (\(store.ledger.baseCurrency))") {
                        TextField("Nhập tỷ giá", text: $rateText).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    if let value = BusinessFormat.parseDecimal(amount), let rate = BusinessFormat.parseDecimal(rateText) {
                        LabeledContent("Quy đổi", value: Theme.money(store.ledger.roundMoney(value * rate), currency: store.ledger.baseCurrency))
                    }
                }
            }
            Section("Nội dung") {
                TextField("Ghi chú giao dịch", text: $memo, axis: .vertical)
                    .lineLimit(2...5)
            }
        }
        .sheet(isPresented: $addFund) { FundEditor(fund: Fund()) { fundID = $0 } }
        .sheet(isPresented: $addPartner) {
            if let side = kind.partnerSide { PartnerEditor(partner: Partner(side: side)) { partnerID = $0 } }
        }
    }

    private func save() throws {
        guard let fundID, let value = BusinessFormat.parseDecimal(amount) else {
            throw BusinessError("Chọn tài khoản quỹ và nhập số tiền.")
        }
        let currency = store.ledger.funds.first { $0.id == fundID }?.currency
        guard let rate = currency == store.ledger.baseCurrency ? Decimal(1) : BusinessFormat.parseDecimal(rateText) else {
            throw BusinessError("Nhập tỷ giá quy đổi của quỹ.")
        }
        let tradingDate = Calendar.current.startOfDay(for: date)
        try store.apply { try $0.postCash(kind: kind, fundID: fundID, partnerID: partnerID, amount: value, date: tradingDate, memo: memo, rate: rate) }
    }
}

struct CashDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var showCancel = false

    var body: some View {
        if let document = store.ledger.cash.first(where: { $0.id == id }) {
            List {
                Section(document.kind.label) {
                    LabeledContent("Tài khoản quỹ", value: document.fundName)
                    LabeledContent("Ngày giao dịch", value: Theme.date(document.date))
                    if let name = document.partnerName { LabeledContent("Đối tác", value: name) }
                    LabeledContent("Số tiền", value: Theme.money(document.amount, currency: document.currency))
                    if document.currency != store.ledger.baseCurrency {
                        LabeledContent("Tỷ giá \(store.ledger.baseCurrency)", value: BusinessFormat.decimalInput(document.rate))
                        LabeledContent("Quy đổi", value: Theme.money(document.convertedAmount, currency: store.ledger.baseCurrency))
                    }
                    if !document.memo.isEmpty { Text(document.memo) }
                }
                if let cancellation = document.cancellation {
                    CancellationSection(cancellation: cancellation)
                } else {
                    Section { Button("Hủy phiếu thu chi", role: .destructive) { showCancel = true } }
                }
            }
            .navigationTitle(document.number)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showCancel) {
                ReasonEditor(heading: "Hủy phiếu thu chi", explanation: "Số dư quỹ và công nợ liên quan được tính lại.") { reason in
                    try store.apply { try $0.cancelCash(id, reason: reason) }
                }
            }
        }
    }
}

struct FundEditor: View {
    @EnvironmentObject private var store: AppStore
    @State private var fund: Fund
    @State private var opening: String
    let onSaved: (UUID) -> Void

    init(fund: Fund, onSaved: @escaping (UUID) -> Void = { _ in }) {
        self.onSaved = onSaved
        _fund = State(initialValue: fund)
        _opening = State(initialValue: BusinessFormat.decimalInput(fund.opening))
    }

    var body: some View {
        let exists = store.ledger.funds.contains { $0.id == fund.id }
        let used = store.ledger.cash.contains { $0.fundID == fund.id }
        EditorScreen(exists ? "Sửa tài khoản quỹ" : "Thêm tài khoản quỹ", save: save, onSaved: { onSaved(fund.id) }) {
            Section {
                TextField("Tên quỹ, ví dụ Tiền mặt tại quầy", text: $fund.name)
                Picker("Loại quỹ", selection: $fund.kind) {
                    ForEach(FundKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .disabled(used)
                Picker("Tiền tệ", selection: $fund.currency) {
                    ForEach(store.ledger.supportedCurrencies, id: \.self) { Text($0).tag($0) }
                }
                .disabled(used)
                LabeledContent("Số dư đầu kỳ") {
                    TextField("0", text: $opening).keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Số dư đầu kỳ")
                        .disabled(used)
                }
            } footer: {
                Text("Nhập số dư ban đầu bằng \(fund.currency). Quỹ đã có giao dịch không đổi tiền tệ.")
            }
        }
    }

    private func save() throws {
        guard let amount = Theme.signedDecimal(opening) else { throw BusinessError("Nhập số dư đầu kỳ hợp lệ.") }
        var updated = fund
        updated.opening = amount
        try store.apply { try $0.saveFund(updated) }
    }
}

struct FundDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var edit: Fund?
    @State private var showArchive = false
    @State private var cutoff = Date.now
    @State private var error: String?

    var body: some View {
        if let fund = store.ledger.funds.first(where: { $0.id == id }) {
            let start = Calendar.current.startOfDay(for: cutoff)
            let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? cutoff
            List {
                Section("Số dư") {
                    LabeledContent("Tiền tệ", value: fund.currency)
                    LabeledContent("Số dư đầu kỳ", value: Theme.money(fund.opening, currency: fund.currency))
                    LabeledContent("Số dư hiện tại", value: Theme.money(store.ledger.fundBalance(id), currency: fund.currency))
                    DatePicker("Ngày đối soát", selection: $cutoff, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Số dư cuối ngày", value: Theme.money(store.ledger.fundBalance(id, through: end), currency: fund.currency))
                }
                Section("Chứng từ đến ngày đối soát") {
                    ForEach(store.ledger.cash.reversed().filter { $0.fundID == id && $0.date < end }) { document in
                        NavigationLink {
                            CashDetail(id: document.id)
                        } label: {
                            EntryRow(title: document.number, subtitle: document.cancellation == nil ? document.kind.label : "Đã hủy",
                                     value: Theme.money(document.kind.isInflow ? document.amount : -document.amount, currency: document.currency))
                        }
                    }
                }
                if fund.archivedAt == nil {
                    Section { Button("Ngừng sử dụng quỹ", role: .destructive) { showArchive = true } }
                } else {
                    Section {
                        Button("Mở lại quỹ") {
                            do { try store.apply { try $0.reactivateFund(id) } }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            .navigationTitle(fund.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if fund.archivedAt == nil { Button("Sửa") { edit = fund } } }
            .sheet(item: $edit) { FundEditor(fund: $0) }
            .sheet(isPresented: $showArchive) {
                ReasonEditor(heading: "Ngừng sử dụng quỹ", explanation: "Cần đối soát số dư về 0 và lịch sử quỹ được giữ lại.") { reason in
                    try store.apply { try $0.archiveFund(id, reason: reason) }
                }
            }
            .errorNotice($error)
        }
    }
}
