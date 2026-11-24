
import SwiftUI
import TradeCore

struct CatalogView: View {
    private enum Grouping: String, CaseIterable, Identifiable {
        case products = "Hàng hóa", customers = "Khách hàng", suppliers = "Nhà cung cấp"
        var id: Self { self }
    }

    private enum Sheet: Identifiable {
        case product, partner(TradeSide)
        var id: String {
            switch self {
            case .product: "product"
            case .partner(let side): side.rawValue
            }
        }
    }

    @EnvironmentObject private var store: AppStore
    @State private var grouping: Grouping = .products
    @State private var search = ""
    @State private var showArchived = false
    @State private var sheet: Sheet?

    var body: some View {
        List {
            Section {
                Picker("Danh mục", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if grouping == .products {
                productsSection
            } else {
                partnersSection(grouping == .customers ? .sale : .purchase)
            }
        }
        .navigationTitle("Danh mục")
        .searchable(text: $search, prompt: grouping == .products ? "Tìm tên hoặc mã hàng" : "Tìm tên đối tác")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Lọc danh mục", systemImage: "line.3.horizontal.decrease.circle") {
                    Toggle("Hiện mục đã ngừng sử dụng", isOn: $showArchived)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Thêm danh mục", systemImage: "plus") { add() }.labelStyle(.iconOnly)
            }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .product: ProductEditor(product: Product())
            case .partner(let side): PartnerEditor(partner: Partner(side: side))
            }
        }
    }

    private var productsSection: some View {
        let products = store.ledger.matchingProducts(search, includingArchived: showArchived)
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let inventory = store.ledger.stockLevels()
        return Section("Hàng hóa") {
            if products.isEmpty {
                EmptyState(title: search.isEmpty ? "Chưa có hàng hóa" : "Không tìm thấy hàng hóa",
                           icon: "shippingbox", detail: search.isEmpty ? "Tạo mặt hàng để lập hóa đơn và chứng từ kho." : "Thử tên hoặc mã hàng khác.",
                           actionTitle: search.isEmpty ? "Thêm hàng hóa" : nil, action: { add() })
            }
            ForEach(products) { product in
                NavigationLink {
                    ProductDetail(id: product.id)
                } label: {
                    EntryRow(title: product.displayName, subtitle: product.archivedAt == nil ? product.code : product.code + " · Đã ngừng sử dụng",
                             value: Theme.count(inventory[product.id]?.quantity ?? 0, unit: product.baseUnit.name), icon: "shippingbox")
                }
            }
        }
    }

    private func partnersSection(_ side: TradeSide) -> some View {
        let query = BusinessFormat.searchKey(search)
        let partners = store.ledger.partners.filter {
            $0.side == side && (showArchived || $0.archivedAt == nil) &&
            (query.isEmpty || BusinessFormat.searchKey($0.name).contains(query) || BusinessFormat.searchKey($0.contact).contains(query))
        }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let debts = store.ledger.debts()
        return Section(side.partnerLabel) {
            if partners.isEmpty {
                EmptyState(title: search.isEmpty ? "Chưa có \(side.partnerLabel.lowercased())" : "Không tìm thấy đối tác",
                           icon: "person.2", detail: search.isEmpty ? "Thêm đối tác để liên kết chứng từ và công nợ." : "Thử tìm theo tên hoặc thông tin liên hệ.",
                           actionTitle: search.isEmpty ? "Thêm \(side.partnerLabel.lowercased())" : nil, action: { add() })
            }
            ForEach(partners) { partner in
                NavigationLink {
                    PartnerDetail(id: partner.id)
                } label: {
                    EntryRow(title: partner.name, subtitle: partner.archivedAt != nil ? "Đã ngừng sử dụng" : (side == .sale ? partner.tier.label : partner.contact),
                             value: Theme.money(debts[partner.id] ?? 0, currency: store.ledger.baseCurrency), icon: "person.crop.circle")
                }
            }
        }
    }

    private func add() {
        switch grouping {
        case .products: sheet = .product
        case .customers: sheet = .partner(.sale)
        case .suppliers: sheet = .partner(.purchase)
        }
    }
}

struct ProductDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var edits: Product?
    @State private var showArchive = false
    @State private var error: String?

    var body: some View {
        if let product = store.ledger.products.first(where: { $0.id == id }) {
            List {
                Section("Thông tin hàng") {
                    LabeledContent("Mã hàng", value: product.code)
                    if let name = product.translatedName {
                        LabeledContent("Tên ngoại ngữ", value: name)
                    }
                    LabeledContent("Đơn vị cơ sở", value: product.baseUnit.name)
                    LabeledContent("Tồn thực tế", value: stock(for: product))
                    LabeledContent("Chờ nhập", value: Theme.count(store.ledger.expectedQuantities(for: .purchase)[id] ?? 0, unit: product.baseUnit.name))
                    LabeledContent("Chờ giao", value: Theme.count(store.ledger.expectedQuantities(for: .sale)[id] ?? 0, unit: product.baseUnit.name))
                }
                if !product.packages.isEmpty {
                    Section("Quy cách đóng gói") {
                        ForEach(product.packages) { unit in
                            LabeledContent(unit.name, value: Theme.count(unit.factor, unit: product.baseUnit.name))
                        }
                    }
                }
                if !product.prices.isEmpty {
                    Section("Bảng giá bán") {
                        ForEach(product.prices) { rule in
                            let unit = product.units.first { $0.id == rule.unitID }
                            EntryRow(title: rule.tier.label, subtitle: unit?.name ?? "", value: "\(BusinessFormat.decimalInput(rule.price)) \(rule.currency)")
                        }
                    }
                }
                if product.archivedAt == nil {
                    Section {
                        Button("Ngừng sử dụng", role: .destructive) { showArchive = true }
                    }
                } else {
                    Section {
                        Button("Mở lại hàng hóa") {
                            do { try store.apply { try $0.reactivateProduct(id) } }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            .navigationTitle(product.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if product.archivedAt == nil { Button("Sửa") { edits = product } }
            }
            .sheet(item: $edits) { ProductEditor(product: $0) }
            .sheet(isPresented: $showArchive) {
                ReasonEditor(heading: "Ngừng sử dụng hàng", explanation: "Các phiếu đã lập vẫn giữ tên hàng và quy cách đã ghi nhận.") { reason in
                    try store.apply { try $0.archiveProduct(id, reason: reason) }
                }
            }
            .errorNotice($error)
        }
    }

    private func stock(for product: Product) -> String {
        let quantity = store.ledger.stockLevels()[product.id]?.quantity ?? 0
        return Theme.count(quantity, unit: product.baseUnit.name)
    }
}

struct ProductEditor: View {
    private struct PackageForm: Identifiable {
        var id = UUID()
        var name = ""
        var factor = ""
    }

    private struct PriceForm: Identifiable {
        var id = UUID()
        var unitID: UUID
        var tier: PriceTier = .retail
        var currency = "CNY"
        var price = ""
    }

    @EnvironmentObject private var store: AppStore
    @State private var product: Product
    @State private var packages: [PackageForm]
    @State private var prices: [PriceForm]
    let onSaved: (UUID) -> Void

    init(product: Product, onSaved: @escaping (UUID) -> Void = { _ in }) {
        self.onSaved = onSaved
        _product = State(initialValue: product)
        _packages = State(initialValue: product.packages.map { PackageForm(id: $0.id, name: $0.name, factor: String($0.factor)) })
        _prices = State(initialValue: product.prices.map {
            PriceForm(id: $0.id, unitID: $0.unitID, tier: $0.tier, currency: $0.currency, price: BusinessFormat.decimalInput($0.price))
        })
    }

    var body: some View {
        let exists = store.ledger.products.contains { $0.id == product.id }
        let used = store.ledger.hasTradeHistory(for: product.id)
        EditorScreen(exists ? "Sửa hàng hóa" : "Thêm hàng hóa", save: save, onSaved: { onSaved(product.id) }) {
            Section("Thông tin hàng") {
                TextField("Mã hàng", text: $product.code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                TextField("Tên tiếng Việt", text: $product.name)
                TextField("Tên ngoại ngữ (tùy chọn)", text: Binding(
                    get: { product.translatedName ?? "" },
                    set: { product.translatedName = $0 }
                ))
                .autocorrectionDisabled()
                TextField("Đơn vị cơ sở, ví dụ Cái", text: $product.baseUnit.name)
                    .disabled(used)
            }
            Section {
                ForEach($packages) { $package in
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Tên quy cách, ví dụ Thùng", text: $package.name)
                        TextField("Số đơn vị cơ sở", text: $package.factor)
                            .keyboardType(.numberPad)
                    }
                    .padding(.vertical, 5)
                }
                .onDelete(perform: removePackages)
                Button("Thêm quy cách", systemImage: "plus") { packages.append(PackageForm()) }
            } header: {
                Text("Quy cách đóng gói")
            } footer: {
                Text("Ví dụ 1 thùng chứa 24 cái, nhập hệ số 24.")
            }

            Section("Bảng giá bán") {
                ForEach($prices) { $price in
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Nhóm giá", selection: $price.tier) {
                            ForEach(PriceTier.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker("Quy cách", selection: $price.unitID) {
                            Text(product.baseUnit.name).tag(product.baseUnit.id)
                            ForEach(packages) { Text($0.name.isEmpty ? "Quy cách mới" : $0.name).tag($0.id) }
                        }
                        TextField("Đơn giá", text: $price.price).keyboardType(.decimalPad)
                        Picker("Tiền tệ", selection: $price.currency) {
                            ForEach(store.ledger.supportedCurrencies, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    .padding(.vertical, 5)
                }
                .onDelete { prices.remove(atOffsets: $0) }
                Button("Thêm giá bán", systemImage: "plus") { prices.append(PriceForm(unitID: product.baseUnit.id)) }
            }
        }
    }

    private func removePackages(_ offsets: IndexSet) {
        let ids = Set(offsets.map { packages[$0].id })
        packages.remove(atOffsets: offsets)
        prices.removeAll { ids.contains($0.unitID) }
    }

    private func save() throws {
        var edited = product
        edited.packages = try packages.map { package in
            guard let factor = Int(BusinessFormat.cleaned(package.factor)) else {
                throw BusinessError("Nhập hệ số quy đổi là số nguyên.")
            }
            return TradeCore.Unit(id: package.id, name: package.name, factor: factor)
        }
        edited.prices = try prices.map { price in
            guard let amount = BusinessFormat.parseDecimal(price.price) else {
                throw BusinessError("Nhập đơn giá cho mỗi dòng bảng giá.")
            }
            return PriceRule(id: price.id, unitID: price.unitID, tier: price.tier, currency: price.currency, price: amount)
        }
        try store.apply { try $0.saveProduct(edited) }
    }
}

struct PartnerEditor: View {
    @EnvironmentObject private var store: AppStore
    @State private var partner: Partner
    let onSaved: (UUID) -> Void

    init(partner: Partner, onSaved: @escaping (UUID) -> Void = { _ in }) {
        _partner = State(initialValue: partner)
        self.onSaved = onSaved
    }

    var body: some View {
        let exists = store.ledger.partners.contains { $0.id == partner.id }
        EditorScreen((exists ? "Sửa " : "Thêm ") + partner.side.partnerLabel.lowercased(), save: {
            try store.apply { try $0.savePartner(partner) }
        }, onSaved: { onSaved(partner.id) }) {
            Section("Thông tin đối tác") {
                TextField("Tên \(partner.side.partnerLabel.lowercased())", text: $partner.name)
                TextField("Điện thoại, địa chỉ hoặc ghi chú", text: $partner.contact, axis: .vertical)
                if partner.side == .sale {
                    Picker("Nhóm khách hàng", selection: $partner.tier) {
                        ForEach(PriceTier.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
            }
        }
    }
}

struct PartnerDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var edit: Partner?
    @State private var showArchive = false
    @State private var error: String?

    var body: some View {
        if let partner = store.ledger.partners.first(where: { $0.id == id }) {
            let debt = store.ledger.debt(for: id)
            List {
                Section("Thông tin đối tác") {
                    LabeledContent("Loại", value: partner.side.partnerLabel)
                    if !partner.contact.isEmpty { LabeledContent("Liên hệ", value: partner.contact) }
                    if partner.side == .sale { LabeledContent("Nhóm khách hàng", value: partner.tier.label) }
                    LabeledContent(debtLabel(partner.side, debt: debt), value: Theme.money(abs(debt), currency: store.ledger.baseCurrency))
                }
                let invoices = store.ledger.invoices.reversed().filter { $0.partnerID == id }
                if !invoices.isEmpty {
                    Section("Hóa đơn") {
                        ForEach(invoices) { invoice in
                            NavigationLink {
                                InvoiceDetail(id: invoice.id)
                            } label: {
                                InvoiceRow(invoice: invoice)
                            }
                        }
                    }
                }
                Section("Phiếu kho") {
                    ForEach(store.ledger.stock.reversed().filter { $0.partnerID == id }) { document in
                        NavigationLink {
                            StockDetail(id: document.id)
                        } label: {
                            EntryRow(title: document.number, subtitle: document.cancellation == nil ? document.kind.label : "Đã hủy", value: Theme.money(document.total, currency: store.ledger.baseCurrency))
                        }
                    }
                }
                Section("Thu chi") {
                    ForEach(store.ledger.cash.reversed().filter { $0.partnerID == id }) { document in
                        NavigationLink {
                            CashDetail(id: document.id)
                        } label: {
                            EntryRow(title: document.number, subtitle: document.cancellation == nil ? document.kind.label : "Đã hủy", value: Theme.money(document.amount, currency: store.ledger.baseCurrency))
                        }
                    }
                }
                if partner.archivedAt == nil {
                    Section {
                        Button("Ngừng sử dụng", role: .destructive) { showArchive = true }
                    }
                } else {
                    Section {
                        Button("Mở lại đối tác") {
                            do { try store.apply { try $0.reactivatePartner(id) } }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            .navigationTitle(partner.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if partner.archivedAt == nil { Button("Sửa") { edit = partner } } }
            .sheet(item: $edit) { PartnerEditor(partner: $0) }
            .sheet(isPresented: $showArchive) {
                ReasonEditor(heading: "Ngừng sử dụng đối tác", explanation: "Lịch sử chứng từ của đối tác được lưu lại.") { reason in
                    try store.apply { try $0.archivePartner(id, reason: reason) }
                }
            }
            .errorNotice($error)
        }
    }

    private func debtLabel(_ side: TradeSide, debt: Decimal) -> String {
        if debt == 0 { return "Công nợ" }
        if debt > 0 { return side == .sale ? "Phải thu" : "Phải trả" }
        return side == .sale ? "Tiền ứng của khách" : "Ứng trước cho nhà cung cấp"
    }
}
