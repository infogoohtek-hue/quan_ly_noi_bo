
import Foundation

extension Ledger {
    public mutating func saveProduct(_ input: Product, at: Date = .now) throws {
        var product = input
        product.code = BusinessFormat.cleaned(input.code)
        product.name = BusinessFormat.cleaned(input.name)
        let translatedName = BusinessFormat.cleaned(input.translatedName ?? "")
        product.translatedName = translatedName.isEmpty ? nil : translatedName
        product.baseUnit.name = BusinessFormat.cleaned(input.baseUnit.name)
        product.baseUnit.factor = 1
        product.packages = input.packages.map {
            Unit(id: $0.id, name: BusinessFormat.cleaned($0.name), factor: $0.factor)
        }
        try require(!product.name.isEmpty && !product.code.isEmpty && !product.baseUnit.name.isEmpty, "Nhập mã hàng, tên hàng và đơn vị cơ sở.")
        try require(product.packages.count <= 30 && product.prices.count <= 200, "Vượt số quy cách hoặc dòng bảng giá cho phép.")
        let unitIDs = Set(product.units.map(\.id))
        try require(product.defaultUnitID.map { unitIDs.contains($0) } ?? true, "Chọn đơn vị mua/bán có trong quy cách.")
        let unitNames = Set(product.units.map { BusinessFormat.searchKey($0.name) })
        try require(unitIDs.count == product.units.count && unitNames.count == product.units.count, "Tên quy cách đóng gói phải khác nhau.")
        try require(product.packages.allSatisfy { !$0.name.isEmpty && (2...1_000_000).contains($0.factor) }, "Mỗi quy cách phải có tên và quy đổi từ 2 đến 1 triệu đơn vị cơ sở.")

        let code = BusinessFormat.searchKey(product.code)
        try require(!products.contains { $0.id != product.id && BusinessFormat.searchKey($0.code) == code }, "Mã hàng đã được sử dụng.")
        var priceKeys = Set<String>()
        var priceIDs = Set<UUID>()
        for index in product.prices.indices {
            var rule = product.prices[index]
            rule.currency = try BusinessFormat.currency(rule.currency)
            try require(baseCurrency == "VND" || supportedCurrencies.contains(rule.currency), "Bảng giá chỉ hỗ trợ CNY hoặc USD.")
            let key = rule.tier.rawValue + rule.unitID.uuidString + rule.currency
            try require(priceKeys.insert(key).inserted && priceIDs.insert(rule.id).inserted, "Trùng nhóm giá, quy cách và tiền tệ.")
            try require(unitIDs.contains(rule.unitID) && !rule.price.isNaN && rule.price >= 0 && rule.price <= BusinessFormat.maxPrice, "Kiểm tra quy cách và đơn giá trong bảng giá.")
            product.prices[index] = rule
        }

        if let index = products.firstIndex(where: { $0.id == product.id }) {
            let old = products[index]
            try require(old.archivedAt == nil, "Mặt hàng đã ngừng sử dụng.")
            if hasTradeHistory(for: product.id) {
                try require(old.baseUnit == product.baseUnit, "Đơn vị cơ sở của hàng đã phát sinh chứng từ phải được giữ nguyên.")
            }
            product.archivedAt = nil
            products[index] = product
            log("Sửa hàng hóa", product.code + " · " + product.name, at: at)
        } else {
            product.archivedAt = nil
            products.append(product)
            log("Tạo hàng hóa", product.code + " · " + product.name, at: at)
        }
    }

    public func hasTradeHistory(for productID: UUID) -> Bool {
        orders.contains { $0.lines.contains { $0.productID == productID } }
            || stock.contains { $0.lines.contains { $0.terms.productID == productID } }
            || invoices.contains { $0.lines.contains { $0.productID == productID } }
    }

    /// Repairs an unused, inverted setup such as base Kiện + package Tút(50).
    /// Historical documents retain their recorded conversion factors.
    public func reversingPackaging(of input: Product, smallerUnitID: UUID) throws -> Product {
        try require(!hasTradeHistory(for: input.id), "Hàng đã có chứng từ nên không thể đảo đơn vị cơ sở. Tạo mã hàng mới với quy cách đúng để giữ lịch sử tồn kho.")
        try require(input.packages.count == 1, "Chỉ đảo trực tiếp khi có một quy cách. Với nhiều quy cách, hãy chỉnh các hệ số tương ứng trước khi lưu.")
        guard let smaller = input.packages.first(where: { $0.id == smallerUnitID }),
              (2...1_000_000).contains(smaller.factor) else { throw BusinessError("Chọn quy cách cần đổi chiều.") }
        var result = input
        result.baseUnit = Unit(id: smaller.id, name: smaller.name, factor: 1)
        result.packages = [Unit(id: input.baseUnit.id, name: input.baseUnit.name, factor: smaller.factor)]
        result.defaultUnitID = input.baseUnit.id
        return result
    }

    public mutating func savePartner(_ input: Partner, at: Date = .now) throws {
        var partner = input
        partner.name = BusinessFormat.cleaned(partner.name)
        partner.contact = BusinessFormat.cleaned(partner.contact)
        partner.archivedAt = nil
        try require(!partner.name.isEmpty, "Nhập tên đối tác.")
        let key = BusinessFormat.searchKey(partner.name)
        try require(!partners.contains { $0.id != partner.id && $0.side == partner.side && BusinessFormat.searchKey($0.name) == key }, "Tên đối tác đã có trong danh mục.")
        if let index = partners.firstIndex(where: { $0.id == partner.id }) {
            let old = partners[index]
            try require(old.archivedAt == nil && old.side == partner.side, "Giữ nguyên loại của đối tác đang hoạt động.")
            partners[index] = partner
            log("Sửa đối tác", partner.name, at: at)
        } else {
            partners.append(partner)
            log("Tạo đối tác", partner.name, at: at)
        }
    }

    public mutating func saveFund(_ input: Fund, at: Date = .now) throws {
        var fund = input
        fund.name = BusinessFormat.cleaned(fund.name)
        fund.archivedAt = nil
        try require(!fund.name.isEmpty, "Nhập tên quỹ.")
        try require(!fund.opening.isNaN && abs(fund.opening) <= BusinessFormat.maxLineAmount && fund.opening == roundMoney(fund.opening), "Nhập số dư đầu kỳ hợp lệ (tối đa 2 số lẻ với CNY/USD).")
        try require(baseCurrency == "VND" ? fund.currency == "VND" : supportedCurrencies.contains(fund.currency), "Chọn tiền tệ được hỗ trợ cho quỹ.")
        let key = BusinessFormat.searchKey(fund.name)
        try require(!funds.contains { $0.id != fund.id && BusinessFormat.searchKey($0.name) == key }, "Tên quỹ đã được sử dụng.")
        if let index = funds.firstIndex(where: { $0.id == fund.id }) {
            let old = funds[index]
            try require(old.archivedAt == nil, "Quỹ đã ngừng sử dụng.")
            if cash.contains(where: { $0.fundID == fund.id }) {
                try require(old.opening == fund.opening && old.kind == fund.kind && old.currency == fund.currency, "Quỹ đã có giao dịch. Giữ nguyên loại quỹ và số dư đầu kỳ.")
            }
            funds[index] = fund
            log("Sửa quỹ", fund.name, at: at)
        } else {
            funds.append(fund)
            log("Tạo quỹ", fund.name, at: at)
        }
    }

    public mutating func archiveProduct(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = products.firstIndex(where: { $0.id == id && $0.archivedAt == nil }) else {
            throw BusinessError("Không tìm thấy mặt hàng đang hoạt động.")
        }
        let info = try cancellation(reason, at: at)
        let onHand = try inventory()[id]?.quantity ?? 0
        try require(onHand == 0, "Cần xử lý số lượng tồn trước khi ngừng sử dụng hàng hóa.")
        let hasOpenOrder = orders.contains { order in
            order.cancellation == nil && order.lines.contains { $0.productID == id && remaining(on: order, line: $0) > 0 }
        }
        try require(!hasOpenOrder, "Mặt hàng vẫn còn trong đơn đang chờ giao.")
        products[index].archivedAt = at
        log("Ngừng sử dụng hàng hóa", products[index].name, at: at, reason: info.reason)
    }

    public mutating func archivePartner(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = partners.firstIndex(where: { $0.id == id && $0.archivedAt == nil }) else {
            throw BusinessError("Không tìm thấy đối tác đang hoạt động.")
        }
        let info = try cancellation(reason, at: at)
        try require(debt(for: id) == 0, "Cần xử lý công nợ trước khi ngừng sử dụng đối tác.")
        let hasOpenOrder = orders.contains { order in
            order.partnerID == id && order.cancellation == nil && order.lines.contains { remaining(on: order, line: $0) > 0 }
        }
        try require(!hasOpenOrder, "Đối tác vẫn có đơn đang chờ giao.")
        partners[index].archivedAt = at
        log("Ngừng sử dụng đối tác", partners[index].name, at: at, reason: info.reason)
    }

    public mutating func archiveFund(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = funds.firstIndex(where: { $0.id == id && $0.archivedAt == nil }) else {
            throw BusinessError("Không tìm thấy quỹ đang hoạt động.")
        }
        let info = try cancellation(reason, at: at)
        try require(fundBalance(id) == 0, "Cần xử lý số dư trước khi ngừng sử dụng quỹ.")
        funds[index].archivedAt = at
        log("Ngừng sử dụng quỹ", funds[index].name, at: at, reason: info.reason)
    }

    public mutating func reactivateProduct(_ id: UUID, at: Date = .now) throws {
        guard let index = products.firstIndex(where: { $0.id == id && $0.archivedAt != nil }) else {
            throw BusinessError("Không tìm thấy mặt hàng đã ngừng sử dụng.")
        }
        products[index].archivedAt = nil
        log("Mở lại hàng hóa", products[index].name, at: at)
    }

    public mutating func reactivatePartner(_ id: UUID, at: Date = .now) throws {
        guard let index = partners.firstIndex(where: { $0.id == id && $0.archivedAt != nil }) else {
            throw BusinessError("Không tìm thấy đối tác đã ngừng sử dụng.")
        }
        partners[index].archivedAt = nil
        log("Mở lại đối tác", partners[index].name, at: at)
    }

    public mutating func reactivateFund(_ id: UUID, at: Date = .now) throws {
        guard let index = funds.firstIndex(where: { $0.id == id && $0.archivedAt != nil }) else {
            throw BusinessError("Không tìm thấy quỹ đã ngừng sử dụng.")
        }
        funds[index].archivedAt = nil
        log("Mở lại quỹ", funds[index].name, at: at)
    }

    public mutating func saveNote(_ input: WorkNote, at: Date = .now) throws {
        var note = input
        note.title = BusinessFormat.cleaned(note.title)
        note.detail = BusinessFormat.cleaned(note.detail)
        try require(!note.title.isEmpty && note.title.count <= 150, "Nhập tiêu đề công việc (tối đa 150 ký tự).")
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            let old = notes[index]
            try require(old.archivedAt == nil, "Công việc đã lưu trữ.")
            note.archivedAt = nil
            note.completedAt = old.completedAt
            notes[index] = note
            log("Sửa công việc", note.title, at: at)
        } else {
            note.archivedAt = nil
            note.completedAt = nil
            notes.append(note)
            log("Tạo công việc", note.title, at: at)
        }
    }

    public mutating func toggleNote(_ id: UUID, at: Date = .now) throws {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.archivedAt == nil }) else {
            throw BusinessError("Không tìm thấy công việc đang sử dụng.")
        }
        let done = notes[index].completedAt == nil
        notes[index].completedAt = done ? at : nil
        log(done ? "Hoàn thành công việc" : "Mở lại công việc", notes[index].title, at: at)
    }

    public mutating func archiveNote(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.archivedAt == nil }) else {
            throw BusinessError("Không tìm thấy công việc đang sử dụng.")
        }
        let info = try cancellation(reason, at: at)
        notes[index].archivedAt = at
        log("Lưu trữ công việc", notes[index].title, at: at, reason: info.reason)
    }
}
