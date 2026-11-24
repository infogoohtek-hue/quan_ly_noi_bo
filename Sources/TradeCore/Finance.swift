
import Foundation

extension Ledger {
    public mutating func postCash(
        kind: CashKind, fundID: UUID, partnerID: UUID?, amount: Decimal,
        date: Date, memo: String, rate: Decimal = 1, at: Date = .now
    ) throws {
        guard let fund = funds.first(where: { $0.id == fundID && $0.archivedAt == nil }) else {
            throw BusinessError("Chọn tài khoản quỹ đang hoạt động.")
        }
        try require(!amount.isNaN && amount > 0 && amount <= BusinessFormat.maxLineAmount && amount == roundMoney(amount),
                    "Nhập số tiền lớn hơn 0, tối đa 2 số lẻ với CNY/USD.")
        try require(Calendar.current.startOfDay(for: date) <= Calendar.current.startOfDay(for: at), "Ngày thu chi phải từ hôm nay trở về trước.")
        let partner: Partner?
        if let side = kind.partnerSide {
            guard let partnerID else { throw BusinessError("Chọn \(side.partnerLabel.lowercased()) cho phiếu.") }
            partner = try activePartner(partnerID, side: side)
        } else {
            partner = nil
            try require(!BusinessFormat.cleaned(memo).isEmpty, "Nhập nội dung khoản thu hoặc chi.")
        }
        _ = try currencyAndRate(fund.currency, rate)
        let converted = roundMoney(amount * rate)
        try require(!converted.isNaN && converted > 0 && converted <= BusinessFormat.maxLineAmount, "Số tiền quy đổi vượt giới hạn hoặc quá nhỏ.")
        var document = CashDocument(
            id: UUID(), number: number(kind.isInflow ? "PT" : "PC", cash.count + 1), kind: kind,
            partnerID: partner?.id, partnerName: partner?.name, fundID: fund.id, fundName: fund.name,
            amount: amount, memo: BusinessFormat.cleaned(memo), date: date
        )
        if baseCurrency != "VND" {
            document.currencyCode = fund.currency
            document.exchangeRate = rate
        }
        cash.append(document)
        log("Chốt phiếu \(kind.isInflow ? "thu" : "chi")", document.number, at: at)
    }

    public mutating func cancelCash(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = cash.firstIndex(where: { $0.id == id && $0.cancellation == nil }) else {
            throw BusinessError("Không tìm thấy phiếu thu chi còn hiệu lực.")
        }
        let document = cash[index]
        try require(funds.contains { $0.id == document.fundID && $0.archivedAt == nil },
                    "Quỹ \(document.fundName) đã ngừng sử dụng, nên không thể hủy phiếu thu chi.")
        if let partnerID = document.partnerID {
            try require(partners.contains { $0.id == partnerID && $0.archivedAt == nil },
                        "Đối tác \(document.partnerName ?? "") đã ngừng sử dụng, nên không thể hủy phiếu thu chi.")
        }
        let info = try cancellation(reason, at: at)
        cash[index].cancellation = info
        log("Hủy phiếu thu chi", cash[index].number, at: at, reason: info.reason)
    }

    public func debts() -> [UUID: Decimal] {
        var result: [UUID: Decimal] = [:]
        for document in stock where document.cancellation == nil {
            result[document.partnerID, default: 0] += document.kind.isReturn ? -document.total : document.total
        }
        for document in cash where document.cancellation == nil {
            guard let partnerID = document.partnerID else { continue }
            switch document.kind {
            case .customerPayment, .supplierPayment:
                result[partnerID, default: 0] -= document.convertedAmount
            case .customerRefund, .supplierRefund:
                result[partnerID, default: 0] += document.convertedAmount
            default: break
            }
        }
        return result
    }

    public func debt(for partnerID: UUID) -> Decimal {
        debts()[partnerID] ?? 0
    }

    public func fundBalance(_ id: UUID, through cutoff: Date? = nil) -> Decimal {
        let opening = funds.first(where: { $0.id == id })?.opening ?? 0
        return cash.lazy.filter { document in
            guard document.fundID == id && document.cancellation == nil else { return false }
            return cutoff.map { document.date < $0 } ?? true
        }.reduce(opening) { total, document in
            total + (document.kind.isInflow ? document.amount : -document.amount)
        }
    }

    public func report(from start: Date, until end: Date) -> PeriodReport {
        var result = PeriodReport()
        for document in stock where document.cancellation == nil && start <= document.postedAt && document.postedAt < end {
            if document.kind == .ship {
                result.revenue += document.total
                result.cost += document.cost
            } else if document.kind == .customerReturn {
                result.revenue -= document.total
                result.cost -= document.cost
            }
        }
        let purchases = Dictionary(uniqueKeysWithValues: invoices.lazy
            .filter { $0.side == .purchase && $0.cancellation == nil }
            .map { ($0.id, $0) })
        for invoice in invoices where invoice.cancellation == nil && start <= invoice.postedAt && invoice.postedAt < end {
            if let purchaseID = invoice.purchaseInvoiceID, let purchase = purchases[purchaseID] {
                result.revenue += invoice.total
                result.cost += purchase.total
            }
        }
        for document in cash where document.cancellation == nil && start <= document.date && document.date < end {
            if document.kind.isInflow { result.cashIn += document.convertedAmount }
            else { result.cashOut += document.convertedAmount }
            if document.kind == .operatingIn { result.operatingIn += document.convertedAmount }
            if document.kind == .operatingOut { result.operatingOut += document.convertedAmount }
        }
        return result
    }
}
