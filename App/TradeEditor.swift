
import SwiftUI
import TradeCore

struct TradeCurrencyDraft {
    var codeText: String
    var rateText: String
    var baseCurrency = "CNY"

    init(code: String = "CNY", rate: Decimal? = nil) {
        codeText = code
        rateText = rate.map(BusinessFormat.decimalInput) ?? (code == "CNY" ? "1" : "")
    }

    var code: String { BusinessFormat.cleaned(codeText).uppercased() }
    var rate: Decimal? { code == baseCurrency ? 1 : BusinessFormat.parseDecimal(rateText) }
}

struct TradeCurrencyFields: View {
    @EnvironmentObject private var store: AppStore
    @Binding var currency: TradeCurrencyDraft
    let clearPrices: () -> Void

    var body: some View {
        Picker("Tiền tệ", selection: $currency.codeText) {
            ForEach(store.ledger.supportedCurrencies, id: \.self) { Text($0).tag($0) }
        }
                .onAppear { currency.baseCurrency = store.ledger.baseCurrency }
                .onChange(of: currency.code) { _, newCode in
                    currency.rateText = newCode == store.ledger.baseCurrency ? "1" : ""
                    clearPrices()
                }
        if currency.code != store.ledger.baseCurrency {
            HStack {
                Text("1 \(currency.code.isEmpty ? "đơn vị" : currency.code) =")
                TextField("Tỷ giá \(store.ledger.baseCurrency)", text: $currency.rateText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(store.ledger.baseCurrency).foregroundStyle(.secondary)
            }
        }
    }
}

private struct TradeLineDraft: Identifiable {
    var id = UUID()
    var product: Product?
    var unit: TradeCore.Unit?
    var oldTerms: TradeLine?
    var quantity = "1"
    var price = ""

    init() {}

    init(line: TradeLine, catalog: [Product]) {
        id = line.id
        oldTerms = line
        product = catalog.first { $0.id == line.productID && $0.archivedAt == nil }
        unit = product?.units.first { $0.id == line.unitID && $0.factor == line.factor }
        quantity = String(line.quantity)
        price = BusinessFormat.decimalInput(line.unitPrice)
    }

    var name: String { product?.displayName ?? oldTerms?.displayName ?? "Chọn hàng hóa" }
    var packageNames: [TradeCore.Unit] { product?.units ?? [] }
}

struct TradeEditor: View {
    let entry: TradeEntry
    let order: TradeOrder?
    @EnvironmentObject private var store: AppStore
    @State private var partnerID: UUID?
    @State private var currency: TradeCurrencyDraft
    @State private var memo: String
    @State private var addPartner = false
    @State private var lines: [TradeLineDraft]

    init(entry: TradeEntry, order: TradeOrder? = nil, catalog: [Product] = []) {
        self.entry = entry
        self.order = order
        _partnerID = State(initialValue: order?.partnerID)
        _currency = State(initialValue: TradeCurrencyDraft(code: order?.currency ?? "CNY", rate: order?.rate))
        _memo = State(initialValue: order?.memo ?? "")
        _lines = State(initialValue: order?.lines.map { TradeLineDraft(line: $0, catalog: catalog) } ?? [TradeLineDraft()])
    }

    var body: some View {
        let partners = store.ledger.partners.filter { $0.side == entry.side && $0.archivedAt == nil }
        let totals = estimatedTotals
        EditorScreen(entry.title, commitTitle: entry.commitTitle, save: save) {
            if entry == .receive || entry == .ship {
                Section {
                    Text("Phiếu ngoài đơn: không liên kết và không cập nhật phần chờ trên đơn hàng.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Đối tác và tỷ giá") {
                Picker(entry.side.partnerLabel, selection: $partnerID) {
                    Text("Chọn \(entry.side.partnerLabel.lowercased())").tag(nil as UUID?)
                    ForEach(partners) { Text($0.name).tag($0.id as UUID?) }
                }
                Button("Thêm \(entry.side.partnerLabel.lowercased())", systemImage: "plus") { addPartner = true }
                TradeCurrencyFields(currency: $currency) {
                    for index in lines.indices { lines[index].price = "" }
                }
            }
            ForEach($lines) { $line in
                let lineID = line.id
                TradeLineFields(line: $line, side: entry.side, partnerID: partnerID, currency: currency.code, remove: {
                    lines.removeAll { $0.id == lineID }
                }, canRemove: lines.count > 1)
            }
            Section {
                Button("Thêm dòng hàng", systemImage: "plus") { lines.append(TradeLineDraft()) }
                    .disabled(lines.count >= 200)
                if currency.code != store.ledger.baseCurrency && !currency.code.isEmpty {
                    LabeledContent("Tổng \(currency.code)", value: BusinessFormat.decimalInput(totals.original))
                }
                LabeledContent(currency.code == store.ledger.baseCurrency ? "Tổng giá trị" : "Tổng quy đổi", value: Theme.money(totals.base, currency: store.ledger.baseCurrency))
                    .font(.headline)
            }
            Section("Ghi chú") {
                TextField("Nội dung", text: $memo, axis: .vertical)
            }
        }
        .sheet(isPresented: $addPartner) {
            PartnerEditor(partner: Partner(side: entry.side)) { partnerID = $0 }
        }
    }

    private var estimatedTotals: (original: Decimal, base: Decimal) {
        let rate = currency.rate ?? 0
        return lines.reduce(into: (original: Decimal(0), base: Decimal(0))) { totals, line in
            guard let qty = Int(BusinessFormat.cleaned(line.quantity)), qty > 0,
                  let price = BusinessFormat.parseDecimal(line.price) else { return }
            let amount = price * Decimal(qty)
            totals.original += amount
            totals.base += store.ledger.roundMoney(amount * rate)
        }
    }

    private func save() throws {
        guard let partnerID, let rate = currency.rate else {
            throw BusinessError("Chọn đối tác và nhập tỷ giá hợp lệ.")
        }
        let inputs = try lines.map { line in
            guard let product = line.product, let unit = line.unit,
                  let quantity = Int(BusinessFormat.cleaned(line.quantity)), quantity > 0,
                  let price = BusinessFormat.parseDecimal(line.price) else {
                throw BusinessError("Chọn hàng, quy cách và nhập số lượng, đơn giá cho từng dòng.")
            }
            return LineInput(id: line.id, productID: product.id, unitID: unit.id, quantity: quantity, unitPrice: price)
        }
        try store.apply {
            switch entry {
            case .buyOrder, .sellOrder:
                try $0.saveOrder(id: order?.id ?? UUID(), side: entry.side, partnerID: partnerID,
                                 currency: currency.code, rate: rate, lines: inputs, memo: memo)
            case .purchaseInvoice:
                try $0.postPurchaseInvoice(supplierID: partnerID, currency: currency.code, rate: rate, lines: inputs, memo: memo)
            case .receive, .ship:
                try $0.postStock(side: entry.side, partnerID: partnerID, currency: currency.code,
                                 rate: rate, lines: inputs, memo: memo)
            }
        }
    }
}

private struct TradeLineFields: View {
    @EnvironmentObject private var store: AppStore
    @Binding var line: TradeLineDraft
    let side: TradeSide
    let partnerID: UUID?
    let currency: String
    let remove: () -> Void
    let canRemove: Bool

    var body: some View {
        let suggestions = line.product.flatMap { product in
            line.unit.map {
                store.ledger.priceSuggestions(productID: product.id, unitID: $0.id, side: side, partnerID: partnerID, currency: currency)
            }
        } ?? []
        Section {
            NavigationLink {
                ProductSelection { product in
                    if line.product?.id != product.id || line.unit == nil {
                        line.product = product
                        line.unit = product.tradeUnit
                        line.oldTerms = nil
                        line.price = ""
                    }
                }
            } label: {
                Label(line.name, systemImage: "shippingbox")
            }
            if line.product != nil {
                Picker("Quy cách", selection: Binding(
                    get: { line.unit?.id },
                    set: { id in
                        guard id != line.unit?.id else { return }
                        line.unit = line.packageNames.first { $0.id == id }
                        line.price = ""
                    }
                )) {
                    if line.unit == nil { Text("Chọn lại quy cách").tag(nil as UUID?) }
                    ForEach(line.packageNames) { unit in
                        Text(unit.factor == 1 ? unit.name : "1 \(unit.name) = \(unit.factor) \(line.product?.baseUnit.name ?? "")")
                            .tag(unit.id as UUID?)
                    }
                }
            }
            LabeledContent("Số lượng") {
                TextField("0", text: $line.quantity)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Số lượng")
            }
            LabeledContent("Đơn giá \(currency)") {
                TextField("0", text: $line.price)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Đơn giá \(currency)")
            }
            if let latest = suggestions.first {
                Menu {
                    ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
                        Button("\(BusinessFormat.decimalInput(suggestion.amount)) \(currency) · \(suggestion.source)") {
                            line.price = BusinessFormat.decimalInput(suggestion.amount)
                        }
                    }
                } label: {
                    LabeledContent {
                        HStack(spacing: 6) {
                            Text("\(BusinessFormat.decimalInput(latest.amount)) \(currency)").monospacedDigit()
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                    } label: {
                        Label("Gợi ý đơn giá", systemImage: "clock.arrow.circlepath")
                    }
                }
            }

            if canRemove { Button("Bỏ dòng hàng", role: .destructive, action: remove) }
        } header: {
            Text("Dòng hàng")
        } footer: {
            if let unit = line.unit, unit.factor > 1,
               let quantity = Int(BusinessFormat.cleaned(line.quantity)), quantity > 0 {
                let result = quantity.multipliedReportingOverflow(by: unit.factor)
                if !result.overflow {
                    Text("Quy đổi \(Theme.count(result.partialValue, unit: line.product?.baseUnit.name ?? ""))")
                }
            }
        }
    }
}

private struct ProductSelection: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var newProduct = false
    @State private var selectedNewProduct: UUID?
    let select: (Product) -> Void

    var body: some View {
        let products = store.ledger.matchingProducts(query).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        List {
            if products.isEmpty {
                EmptyState(title: "Không tìm thấy hàng", icon: "shippingbox", detail: "Tìm theo tên, mã hàng hoặc thêm một mặt hàng mới.",
                           actionTitle: "Thêm hàng hóa", action: { newProduct = true })
            } else {
                ForEach(products) { product in
                    Button {
                        select(product)
                        dismiss()
                    } label: {
                        EntryRow(title: product.displayName, subtitle: product.code, icon: "shippingbox")
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .navigationTitle("Chọn hàng hóa")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nhập tên hoặc mã hàng")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Thêm hàng", systemImage: "plus") { newProduct = true }.labelStyle(.iconOnly)
            }
        }
        .sheet(isPresented: $newProduct, onDismiss: {
            if let id = selectedNewProduct, let product = store.ledger.products.first(where: { $0.id == id }) {
                select(product)
                selectedNewProduct = nil
                dismiss()
            }
        }) {
            ProductEditor(product: Product(name: BusinessFormat.cleaned(query))) { selectedNewProduct = $0 }
        }
    }
}
