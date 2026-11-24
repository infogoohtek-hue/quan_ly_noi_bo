import SwiftUI
import TradeCore

private extension TradeInvoice {
    var kindLabel: String { side == .purchase ? "Hóa đơn mua" : "Hóa đơn bán" }
}

struct InvoiceRow: View {
    @EnvironmentObject private var store: AppStore
    let invoice: TradeInvoice

    var body: some View {
        let subtitle = [invoice.kindLabel, invoice.partnerName, store.ledger.invoiceStatus(invoice)]
            .compactMap { $0 }
            .joined(separator: " · ")
        EntryRow(title: invoice.number, subtitle: subtitle, value: Theme.money(invoice.total, currency: store.ledger.baseCurrency), icon: "doc.text")
    }
}

struct InvoiceDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var showReceipt = false
    @State private var showSale = false
    @State private var showCancel = false
    @State private var error: String?

    var body: some View {
        if let invoice = store.ledger.invoices.first(where: { $0.id == id }) {
            let purchase = store.ledger.invoices.first { $0.id == invoice.purchaseInvoiceID }
            let receipts = store.ledger.stock.filter { $0.purchaseInvoiceID == id }
            let sales = store.ledger.invoices.filter { $0.purchaseInvoiceID == id }
            let canConvert = store.ledger.canConvert(invoice)
            List {
                Section(invoice.kindLabel) {
                    LabeledContent("Trạng thái", value: store.ledger.invoiceStatus(invoice))
                    if let partner = invoice.partnerName {
                        LabeledContent(invoice.side.partnerLabel, value: partner)
                    }
                    LabeledContent("Ngày lập", value: Theme.dateTime(invoice.postedAt))
                    LabeledContent("Tiền tệ", value: invoice.currency)
                    if invoice.currency != store.ledger.baseCurrency {
                        LabeledContent("Tỷ giá \(store.ledger.baseCurrency)", value: BusinessFormat.decimalInput(invoice.rate))
                    }
                    if invoice.currency != store.ledger.baseCurrency {
                        LabeledContent("Tổng \(invoice.currency)", value: BusinessFormat.decimalInput(invoice.totalInCurrency))
                    }
                    LabeledContent(invoice.currency == store.ledger.baseCurrency ? "Tổng giá trị" : "Tổng quy đổi", value: Theme.money(invoice.total, currency: store.ledger.baseCurrency))
                    if let purchase {
                        LabeledContent("Giá vốn", value: Theme.money(purchase.total, currency: store.ledger.baseCurrency))
                        LabeledContent("Lợi nhuận gộp", value: Theme.money(invoice.total - purchase.total, currency: store.ledger.baseCurrency))
                            .font(.headline)
                    }
                    if !invoice.memo.isEmpty { Text(invoice.memo) }
                }

                if canConvert {
                    Section {
                        Button("Lập phiếu nhập kho", systemImage: "tray.and.arrow.down") { showReceipt = true }
                        Button("Lập hóa đơn bán", systemImage: "doc.text") { showSale = true }
                    } footer: {
                        Text("Hóa đơn bán lấy số lượng và giá vốn từ hóa đơn mua, rồi ghi kết quả vào báo cáo lợi nhuận.")
                    }
                }

                Section("Hàng hóa") {
                    ForEach(invoice.lines) { line in
                        EntryRow(title: line.displayName,
                                 subtitle: "\(line.productCode) · \(line.quantity) \(line.unitName) × \(BusinessFormat.decimalInput(line.unitPrice)) \(invoice.currency)",
                                 value: Theme.money(line.amount, currency: store.ledger.baseCurrency))
                    }
                }

                if purchase != nil || !receipts.isEmpty || !sales.isEmpty {
                    Section("Chứng từ liên quan") {
                        if let purchase {
                            NavigationLink {
                                InvoiceDetail(id: purchase.id)
                            } label: {
                                InvoiceRow(invoice: purchase)
                            }
                        }
                        ForEach(receipts) { receipt in
                            NavigationLink {
                                StockDetail(id: receipt.id)
                            } label: {
                                EntryRow(title: receipt.number, subtitle: receipt.cancellation == nil ? "Phiếu nhập kho" : "Đã hủy",
                                         value: Theme.money(receipt.total, currency: store.ledger.baseCurrency), icon: "tray.and.arrow.down")
                            }
                        }
                        ForEach(sales) { sale in
                            NavigationLink {
                                InvoiceDetail(id: sale.id)
                            } label: {
                                InvoiceRow(invoice: sale)
                            }
                        }
                    }
                }

                if let cancellation = invoice.cancellation {
                    CancellationSection(cancellation: cancellation)
                } else if canConvert || invoice.side == .sale {
                    Section {
                        Button("Hủy hóa đơn", role: .destructive) { showCancel = true }
                    }
                }
            }
            .navigationTitle(invoice.number)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Lập phiếu nhập kho?", isPresented: $showReceipt, titleVisibility: .visible) {
                Button("Chốt phiếu nhập kho", action: postReceipt)
            } message: {
                Text("Phiếu dùng số lượng, đơn giá và tỷ giá trên hóa đơn mua để cập nhật tồn kho và công nợ nhà cung cấp.")
            }
            .sheet(isPresented: $showSale) {
                SaleInvoiceEditor(purchase: invoice)
            }
            .sheet(isPresented: $showCancel) {
                ReasonEditor(heading: "Hủy hóa đơn",
                             explanation: invoice.side == .sale
                                ? "Báo cáo sẽ tính lại lợi nhuận. Hóa đơn mua có thể được xử lý lại."
                                : "Hóa đơn đã hủy vẫn xuất hiện trong lịch sử.") { reason in
                    try store.apply { try $0.cancelInvoice(id, reason: reason) }
                }
            }
            .errorNotice($error)
        }
    }

    private func postReceipt() {
        do { try store.apply { try $0.postReceipt(fromPurchaseInvoice: id) } }
        catch { self.error = error.localizedDescription }
    }
}

private struct SaleInvoiceEditor: View {
    private struct SaleLineDraft: Identifiable {
        let purchaseLine: TradeLine
        var price = ""
        var id: UUID { purchaseLine.id }
    }

    @EnvironmentObject private var store: AppStore
    let purchase: TradeInvoice
    @State private var customerID: UUID?
    @State private var currency: TradeCurrencyDraft
    @State private var lines: [SaleLineDraft]
    @State private var memo = ""

    init(purchase: TradeInvoice) {
        self.purchase = purchase
        _currency = State(initialValue: TradeCurrencyDraft())
        _lines = State(initialValue: purchase.lines.map { SaleLineDraft(purchaseLine: $0) })
    }

    var body: some View {
        let customers = store.ledger.partners.filter { $0.side == .sale && $0.archivedAt == nil }
        EditorScreen("Hóa đơn bán", commitTitle: "Lưu hóa đơn", save: save) {
            Section("Hóa đơn mua") {
                LabeledContent("Số hóa đơn", value: purchase.number)
                LabeledContent("Giá vốn quy đổi", value: Theme.money(purchase.total, currency: store.ledger.baseCurrency))
            }
            Section("Đối tác và tỷ giá bán") {
                Picker("Khách hàng", selection: $customerID) {
                    Text("Tùy chọn").tag(nil as UUID?)
                    ForEach(customers) { Text($0.name).tag($0.id as UUID?) }
                }
                TradeCurrencyFields(currency: $currency) {
                    for index in lines.indices { lines[index].price = "" }
                }
            }
            ForEach($lines) { $line in
                let item = line.purchaseLine
                Section {
                    LabeledContent("Số lượng", value: Theme.count(item.quantity, unit: item.unitName))
                    LabeledContent("Đơn giá mua", value: "\(BusinessFormat.decimalInput(item.unitPrice)) \(purchase.currency)")
                    LabeledContent("Đơn giá bán \(currency.code)") {
                        TextField("0", text: $line.price)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Đơn giá bán \(item.displayName)")
                    }
                } header: {
                    Text(item.displayName)
                }
            }
            if let totals = estimatedTotals {
                Section("Tổng giá trị") {
                    if currency.code != store.ledger.baseCurrency {
                        LabeledContent("Tổng \(currency.code)", value: BusinessFormat.decimalInput(totals.original))
                    }
                    LabeledContent("Doanh thu", value: Theme.money(totals.base, currency: store.ledger.baseCurrency))
                    LabeledContent("Lợi nhuận gộp", value: Theme.money(totals.base - purchase.total, currency: store.ledger.baseCurrency))
                        .font(.headline)
                }
            }
            Section("Ghi chú") {
                TextField("Nội dung", text: $memo, axis: .vertical)
            }
        }
    }

    private var estimatedTotals: (original: Decimal, base: Decimal)? {
        guard let rate = currency.rate, rate > 0 else { return nil }
        var original = Decimal(0)
        var base = Decimal(0)
        for line in lines {
            guard let price = BusinessFormat.parseDecimal(line.price) else { return nil }
            let amount = price * Decimal(line.purchaseLine.quantity)
            original += amount
            base += store.ledger.roundMoney(amount * rate)
        }
        return (original, base)
    }

    private func save() throws {
        guard let rate = currency.rate else { throw BusinessError("Nhập tỷ giá bán hợp lệ.") }
        let prices = try Dictionary(uniqueKeysWithValues: lines.map { line in
            guard let price = BusinessFormat.parseDecimal(line.price) else {
                throw BusinessError("Nhập đơn giá bán của \(line.purchaseLine.displayName).")
            }
            return (line.id, price)
        })
        try store.apply {
            try $0.postSaleInvoice(from: purchase.id, customerID: customerID, currency: currency.code,
                                   rate: rate, prices: prices, memo: memo)
        }
    }
}
