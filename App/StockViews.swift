
import SwiftUI
import TradeCore

enum TradeEntry: String, Identifiable {
    case buyOrder, sellOrder, purchaseInvoice, receive, ship
    var id: Self { self }

    var side: TradeSide {
        switch self {
        case .buyOrder, .purchaseInvoice, .receive: .purchase
        case .sellOrder, .ship: .sale
        }
    }

    var title: String {
        switch self {
        case .buyOrder: "Đơn đặt mua"
        case .sellOrder: "Đơn đặt bán"
        case .purchaseInvoice: "Hóa đơn mua"
        case .receive: "Phiếu nhập kho"
        case .ship: "Phiếu xuất kho"
        }
    }

    var commitTitle: String {
        switch self {
        case .buyOrder, .sellOrder: "Lưu đơn"
        case .purchaseInvoice: "Lưu hóa đơn"
        case .receive, .ship: "Chốt phiếu"
        }
    }
}

struct StockView: View {
    private enum Grouping: String, CaseIterable, Identifiable {
        case orders = "Đơn hàng", invoices = "Hóa đơn", movements = "Phiếu kho", inventory = "Tồn kho"
        var id: Self { self }
    }

    @EnvironmentObject private var store: AppStore
    @State private var grouping: Grouping = .orders
    @State private var side: TradeSide?
    @State private var query = ""
    @State private var entry: TradeEntry?

    var body: some View {
        List {
            Section {
                Picker("Nghiệp vụ kho", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            switch grouping {
            case .orders: orders
            case .invoices: invoices
            case .movements: movements
            case .inventory: inventory
            }
        }
        .navigationTitle("Kho hàng")
        .searchable(text: $query, prompt: "Tìm chứng từ hoặc hàng hóa")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Lọc mua bán", systemImage: "line.3.horizontal.decrease.circle") {
                    Picker("Loại giao dịch", selection: $side) {
                        Text("Tất cả").tag(nil as TradeSide?)
                        Text("Mua hàng").tag(TradeSide.purchase as TradeSide?)
                        Text("Bán hàng").tag(TradeSide.sale as TradeSide?)
                    }
                }
                .disabled(grouping == .inventory)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Lập chứng từ", systemImage: "plus") {
                    Button("Đơn đặt mua", systemImage: "cart") { start(.buyOrder) }
                    Button("Đơn đặt bán", systemImage: "bag") { start(.sellOrder) }
                    Divider()
                    Button("Hóa đơn mua", systemImage: "doc.text") { start(.purchaseInvoice) }
                    Divider()
                    Button("Phiếu nhập kho", systemImage: "tray.and.arrow.down") { start(.receive) }
                    Button("Phiếu xuất kho", systemImage: "tray.and.arrow.up") { start(.ship) }
                }
            }
        }
        .sheet(item: $entry) { TradeEditor(entry: $0) }
    }

    private var orders: some View {
        let items = store.ledger.orders.reversed().filter { order in
            (side == nil || order.side == side) &&
            matches([order.number, order.partnerName] + order.lines.map(\.displayName))
        }
        return Section {
            if items.isEmpty {
                EmptyState(title: query.isEmpty ? "Chưa có đơn hàng" : "Không tìm thấy đơn hàng", icon: "bag",
                           detail: query.isEmpty ? "Lập đơn để theo dõi hàng chờ nhập hoặc chờ giao." : "Thử tìm theo số đơn, đối tác hoặc tên hàng.")
            }
            ForEach(items) { order in
                NavigationLink {
                    OrderDetail(id: order.id)
                } label: {
                    EntryRow(title: order.partnerName, subtitle: order.number + " · " + store.ledger.orderStatus(order),
                             value: Theme.money(order.totalInCurrency, currency: order.currency), icon: order.side == .purchase ? "cart" : "bag")
                }
            }
        }
    }

    private var invoices: some View {
        let items = store.ledger.invoices.reversed().filter { invoice in
            (side == nil || invoice.side == side) &&
            matches([invoice.number, invoice.partnerName ?? ""] + invoice.lines.flatMap { [$0.displayName, $0.productCode] })
        }
        return Section {
            if items.isEmpty {
                EmptyState(title: query.isEmpty ? "Chưa có hóa đơn" : "Không tìm thấy hóa đơn", icon: "doc.text",
                           detail: query.isEmpty ? "Từ hóa đơn mua, bạn có thể lập phiếu nhập kho hoặc hóa đơn bán." : "Thử tìm theo số hóa đơn, đối tác hoặc tên hàng.",
                           actionTitle: query.isEmpty ? "Lập hóa đơn mua" : nil, action: { start(.purchaseInvoice) })
            }
            ForEach(items) { invoice in
                NavigationLink {
                    InvoiceDetail(id: invoice.id)
                } label: {
                    InvoiceRow(invoice: invoice)
                }
            }
        }
    }

    private var movements: some View {
        let items = store.ledger.stock.reversed().filter { document in
            (side == nil || document.kind.side == side) &&
            matches([document.number, document.partnerName] + document.lines.map(\.terms.displayName))
        }
        return Section {
            if items.isEmpty {
                EmptyState(title: query.isEmpty ? "Chưa có phiếu kho" : "Không tìm thấy phiếu kho", icon: "tray",
                           detail: query.isEmpty ? "Lập phiếu khi nhận hàng, giao hàng hoặc trả hàng." : "Thử tìm theo số phiếu, đối tác hoặc tên hàng.")
            }
            ForEach(items) { document in
                NavigationLink {
                    StockDetail(id: document.id)
                } label: {
                    let status = document.cancellation == nil ? document.kind.label : "Đã hủy"
                    EntryRow(title: document.partnerName, subtitle: document.number + " · " + status,
                             value: Theme.money(document.total, currency: store.ledger.baseCurrency), icon: document.kind.isInbound ? "tray.and.arrow.down" : "tray.and.arrow.up")
                }
            }
        }
    }

    private var inventory: some View {
        let products = store.ledger.matchingProducts(query)
        let levels = store.ledger.stockLevels()
        let inbound = store.ledger.expectedQuantities(for: .purchase)
        let outbound = store.ledger.expectedQuantities(for: .sale)
        return Section {
            if products.isEmpty {
                EmptyState(title: "Chưa có hàng để hiển thị", icon: "shippingbox", detail: "Tạo hoặc tìm mặt hàng trong Danh mục.")
            }
            ForEach(products) { product in
                let incoming = inbound[product.id] ?? 0
                let outgoing = outbound[product.id] ?? 0
                let onHand = levels[product.id]?.quantity ?? 0
                let held = min(onHand, outgoing)
                NavigationLink {
                    ProductDetail(id: product.id)
                } label: {
                    EntryRow(title: product.displayName,
                             subtitle: "Chờ nhập \(incoming.formatted()) · Chờ giao \(outgoing.formatted()) · Giữ \(held.formatted())",
                             value: Theme.count(onHand, unit: product.baseUnit.name),
                             icon: "shippingbox")
                }
            }
        }
    }

    private func matches(_ values: [String]) -> Bool {
        let key = BusinessFormat.searchKey(query)
        return key.isEmpty || values.contains { BusinessFormat.searchKey($0).contains(key) }
    }

    private func start(_ type: TradeEntry) {
        switch type {
        case .buyOrder, .sellOrder: grouping = .orders
        case .purchaseInvoice: grouping = .invoices
        case .receive, .ship: grouping = .movements
        }
        side = nil
        query = ""
        entry = type
    }
}

struct OrderDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var edit: TradeOrder?
    @State private var showFulfill = false
    @State private var showCancel = false
    @State private var showPDF = false

    var body: some View {
        if let order = store.ledger.orders.first(where: { $0.id == id }) {
            let pending = order.lines.contains { store.ledger.remaining(on: order, line: $0) > 0 }
            List {
                Section("Đơn hàng") {
                    LabeledContent("Trạng thái", value: store.ledger.orderStatus(order))
                    LabeledContent(order.side.partnerLabel, value: order.partnerName)
                    LabeledContent("Ngày lập", value: Theme.dateTime(order.createdAt))
                    LabeledContent("Tiền tệ", value: order.currency)
                    if order.currency != store.ledger.baseCurrency {
                        LabeledContent("Tỷ giá \(store.ledger.baseCurrency)", value: BusinessFormat.decimalInput(order.rate))
                    }
                    LabeledContent("Tổng giá trị", value: Theme.money(order.totalInCurrency, currency: order.currency))
                    if order.currency != store.ledger.baseCurrency {
                        LabeledContent("Tổng quy đổi", value: Theme.money(order.total, currency: store.ledger.baseCurrency))
                    }
                    if !order.memo.isEmpty { Text(order.memo) }
                }
                Section("Hàng hóa") {
                    ForEach(order.lines) { line in
                        let left = store.ledger.remaining(on: order, line: line)
                        let status = order.cancellation == nil ? "Còn \(left) \(line.unitName)" : "Đã thực hiện \(line.quantity - left) \(line.unitName)"
                        EntryRow(title: line.displayName,
                                 subtitle: "\(line.quantity) \(line.unitName) × \(BusinessFormat.decimalInput(line.unitPrice)) \(order.currency)\n\(status)",
                                 value: Theme.money(line.amountInCurrency, currency: order.currency))
                    }
                }
                Section {
                    Button("Xuất PDF giá đơn hàng", systemImage: "doc.richtext") { showPDF = true }
                }
                let receipts = store.ledger.stock.filter { $0.orderID == id }
                if !receipts.isEmpty {
                    Section("Phiếu kho liên quan") {
                        ForEach(receipts) { document in
                            NavigationLink {
                                StockDetail(id: document.id)
                            } label: {
                                EntryRow(title: document.number,
                                         subtitle: document.cancellation == nil ? Theme.dateTime(document.postedAt) : "Đã hủy",
                                         value: Theme.money(document.total, currency: store.ledger.baseCurrency))
                            }
                        }
                    }
                }
                if let cancellation = order.cancellation {
                    CancellationSection(cancellation: cancellation)
                } else if pending {
                    Section {
                        Button(order.side == .purchase ? "Lập phiếu nhập kho" : "Lập phiếu xuất kho",
                               systemImage: order.side == .purchase ? "tray.and.arrow.down" : "tray.and.arrow.up") { showFulfill = true }
                        Button("Hủy phần chưa thực hiện", role: .destructive) { showCancel = true }
                    }
                }
            }
            .navigationTitle(order.number)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if store.ledger.canEdit(order) { Button("Sửa") { edit = order } } }
            .sheet(item: $edit) { order in
                TradeEditor(entry: order.side == .purchase ? .buyOrder : .sellOrder, order: order, catalog: store.ledger.products)
            }
            .sheet(isPresented: $showPDF) {
                OrderPDFPreview(order: order, status: store.ledger.orderStatus(order), baseCurrency: store.ledger.baseCurrency)
            }
            .sheet(isPresented: $showFulfill) {
                let lines = order.lines.map {
                    QuantityDraft(id: $0.id, label: $0.productName, unit: $0.unitName, maximum: store.ledger.remaining(on: order, line: $0))
                }
                QuantityEditor(title: order.side == .purchase ? "Nhập theo đơn" : "Xuất theo đơn", lines: lines) { quantities, memo in
                    try store.apply { try $0.fulfill(order.id, quantities: quantities, memo: memo) }
                }
            }
            .sheet(isPresented: $showCancel) {
                ReasonEditor(heading: "Hủy phần chưa thực hiện", explanation: "Các phiếu kho đã chốt vẫn được tính vào tồn và công nợ.") { reason in
                    try store.apply { try $0.cancelOrder(id, reason: reason) }
                }
            }
        }
    }
}

struct StockDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AppStore
    @State private var showReturn = false
    @State private var showCancel = false

    var body: some View {
        if let document = store.ledger.stock.first(where: { $0.id == id }) {
            let canReturn = !document.kind.isReturn && document.lines.contains {
                store.ledger.remainingReturn(on: document, line: $0) > 0
            }
            List {
                Section(document.kind.label) {
                    LabeledContent(document.kind.side.partnerLabel, value: document.partnerName)
                    LabeledContent("Ngày chốt", value: Theme.dateTime(document.postedAt))
                    LabeledContent("Tiền tệ", value: document.currency)
                    if document.currency != store.ledger.baseCurrency {
                        LabeledContent("Tỷ giá \(store.ledger.baseCurrency)", value: BusinessFormat.decimalInput(document.rate))
                    }
                    LabeledContent("Tổng giá trị", value: Theme.money(document.total, currency: store.ledger.baseCurrency))
                    if document.kind.side == .sale { LabeledContent("Giá vốn", value: Theme.money(document.cost, currency: store.ledger.baseCurrency)) }
                    if !document.memo.isEmpty { Text(document.memo) }
                }

                Section("Hàng hóa") {
                    ForEach(document.lines) { line in
                        let terms = line.terms
                        EntryRow(title: terms.displayName,
                                 subtitle: "\(line.quantity) \(terms.unitName) × \(BusinessFormat.decimalInput(terms.unitPrice)) \(document.currency)",
                                 value: Theme.money(line.amount, currency: store.ledger.baseCurrency))
                    }
                }

                Section("Chứng từ liên quan") {
                    if let purchaseID = document.purchaseInvoiceID,
                       let purchase = store.ledger.invoices.first(where: { $0.id == purchaseID }) {
                        NavigationLink("Hóa đơn mua \(purchase.number)") { InvoiceDetail(id: purchaseID) }
                    }
                    if let orderID = document.orderID,
                       let order = store.ledger.orders.first(where: { $0.id == orderID }) {
                        NavigationLink(order.number) { OrderDetail(id: orderID) }
                    }
                    if let originalID = document.originalID,
                       let original = store.ledger.stock.first(where: { $0.id == originalID }) {
                        NavigationLink("Phiếu gốc \(original.number)") { StockDetail(id: originalID) }
                    }
                    ForEach(store.ledger.stock.filter { $0.originalID == id }) { returned in
                        NavigationLink {
                            StockDetail(id: returned.id)
                        } label: {
                            EntryRow(title: returned.number,
                                     subtitle: returned.cancellation == nil ? returned.kind.label : "Đã hủy",
                                     value: Theme.money(returned.total, currency: store.ledger.baseCurrency))
                        }
                    }
                    if document.orderID == nil && document.originalID == nil && document.purchaseInvoiceID == nil &&
                        !store.ledger.stock.contains(where: { $0.originalID == id }) {
                        Text("Chưa có chứng từ liên quan").foregroundStyle(.secondary)
                    }
                }

                if let cancellation = document.cancellation {
                    CancellationSection(cancellation: cancellation)
                } else {
                    Section {
                        if canReturn {
                            Button(document.kind == .ship ? "Khách trả hàng" : "Trả nhà cung cấp",
                                   systemImage: "arrow.uturn.backward") { showReturn = true }
                        }
                        Button("Hủy phiếu kho", role: .destructive) { showCancel = true }
                    }
                }
            }
            .navigationTitle(document.number)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showReturn) {
                let lines = document.lines.map {
                    QuantityDraft(id: $0.id, label: $0.terms.productName, unit: $0.terms.unitName,
                                  maximum: store.ledger.remainingReturn(on: document, line: $0))
                }
                QuantityEditor(title: document.kind == .ship ? "Khách trả hàng" : "Trả nhà cung cấp", lines: lines) { quantities, memo in
                    try store.apply { try $0.returnStock(from: id, quantities: quantities, memo: memo) }
                }
            }
            .sheet(isPresented: $showCancel) {
                ReasonEditor(heading: "Hủy phiếu kho", explanation: "Tồn kho và công nợ sẽ được tính lại. Phiếu hủy vẫn xuất hiện trong lịch sử.") { reason in
                    try store.apply { try $0.cancelStock(id, reason: reason) }
                }
            }
        }
    }
}

struct QuantityDraft: Identifiable {
    let id: UUID
    let label: String
    let unit: String
    let maximum: Int
    var value = ""
}

struct QuantityEditor: View {
    let title: String
    let save: ([LineQuantity], String) throws -> Void
    @State private var lines: [QuantityDraft]
    @State private var memo = ""

    init(title: String, lines: [QuantityDraft], save: @escaping ([LineQuantity], String) throws -> Void) {
        self.title = title
        self.save = save
        _lines = State(initialValue: lines.filter { $0.maximum > 0 })
    }

    var body: some View {
        EditorScreen(title, commitTitle: "Chốt phiếu", save: commit) {
            Section {
                ForEach($lines) { $line in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(line.label).font(.headline)
                        Text("Tối đa \(line.maximum) \(line.unit)").font(.caption).foregroundStyle(.secondary)
                        TextField("Số lượng \(line.unit)", text: $line.value)
                            .keyboardType(.numberPad)
                    }
                    .padding(.vertical, 4)
                }
                Button("Điền toàn bộ số lượng") {
                    for index in lines.indices { lines[index].value = String(lines[index].maximum) }
                }
            } header: {
                Text("Số lượng theo quy cách trên chứng từ gốc")
            } footer: {
                Text("Để trống những dòng chưa xử lý trong đợt này.")
            }
            Section("Ghi chú") {
                TextField("Nội dung", text: $memo, axis: .vertical)
            }
        }
    }

    private func commit() throws {
        let quantities = try lines.compactMap { line -> LineQuantity? in
            let text = BusinessFormat.cleaned(line.value)
            guard !text.isEmpty, text != "0" else { return nil }
            guard let value = Int(text), (1...line.maximum).contains(value) else {
                throw BusinessError("Số lượng của \(line.label) phải từ 1 đến \(line.maximum).")
            }
            return LineQuantity(lineID: line.id, quantity: value)
        }
        try save(quantities, memo)
    }
}
