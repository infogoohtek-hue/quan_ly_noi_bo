import PDFKit
import SwiftUI
import TradeCore
import UIKit
import UniformTypeIdentifiers

enum OrderPDFLanguage: String, CaseIterable, Identifiable {
    case vietnamese = "vi", chinese = "zh"
    var id: String { rawValue }
    var label: String { self == .vietnamese ? "Tiếng Việt" : "中文 (Tiếng Trung)" }
    var locale: Locale { Locale(identifier: self == .vietnamese ? "vi_VN" : "zh_CN") }

    func text(_ vietnamese: String, _ chinese: String) -> String {
        self == .vietnamese ? vietnamese : chinese
    }

    func currencyLabel(_ code: String) -> String {
        guard self == .chinese else { return code }
        switch code {
        case "CNY": return "元"
        case "USD": return "美元"
        case "VND": return "越南盾"
        case "EUR": return "欧元"
        default: return code
        }
    }

    func status(_ value: String) -> String {
        guard self == .chinese else { return value }
        switch value {
        case "Đã hủy phần còn lại": return "剩余部分已取消"
        case "Đã hủy": return "已取消"
        case "Đã hoàn tất": return "已完成"
        case "Đã nhận một phần": return "部分已收货"
        case "Đã giao một phần": return "部分已发货"
        case "Chờ nhận hàng": return "待收货"
        case "Chờ giao hàng": return "待发货"
        default: return value
        }
    }

    func productName(_ line: TradeLine) -> String {
        guard self == .chinese, let translation = line.translatedProductName,
              !BusinessFormat.cleaned(translation).isEmpty else { return line.productName }
        return translation
    }

    func unit(_ name: String) -> String {
        guard self == .chinese else { return name }
        switch BusinessFormat.cleaned(name).lowercased() {
        case "cái", "chiếc": return "个"
        case "bộ": return "套"
        case "thùng": return "箱"
        case "kiện": return "件"
        case "hộp": return "盒"
        case "gói": return "包"
        case "túi": return "袋"
        case "đôi": return "双"
        case "mét", "m": return "米"
        case "cuộn": return "卷"
        case "thanh": return "根"
        case "tấm": return "张"
        case "chai": return "瓶"
        case "lít": return "升"
        case "tấn": return "吨"
        default: return name
        }
    }
}

struct OrderPDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw BusinessError("Không đọc được PDF.")
        }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct OrderPDFPreview: View {
    let order: TradeOrder
    let status: String
    let baseCurrency: String
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data
    @State private var exporting = false
    @State private var error: String?
    @State private var language: OrderPDFLanguage = .vietnamese

    init(order: TradeOrder, status: String, baseCurrency: String) {
        self.order = order
        self.status = status
        self.baseCurrency = baseCurrency
        _data = State(initialValue: OrderPDF.make(order: order, status: status, baseCurrency: baseCurrency))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Ngôn ngữ PDF", selection: $language) {
                    ForEach(OrderPDFLanguage.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding()
                if language == .chinese {
                    Text("Tên hàng lấy từ tên ngoại ngữ đã lưu; chưa có thì giữ tên gốc. Tên đối tác và ghi chú giữ nguyên nội dung đã nhập.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
                PDFPages(data: data)
            }
                .onChange(of: language) { _, selected in
                    data = OrderPDF.make(order: order, status: status, language: selected, baseCurrency: baseCurrency)
                }
                .navigationTitle("PDF giá đơn hàng")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Lưu PDF", systemImage: "square.and.arrow.down") { exporting = true }
                    }
                }
                .fileExporter(isPresented: $exporting, document: OrderPDFFile(data: data),
                              contentType: .pdf, defaultFilename: "Gia-don-hang-\(order.number)-\(language.rawValue)") { result in
                    if case .failure(let failure) = result { error = failure.localizedDescription }
                }
                .errorNotice($error)
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let data: Data
    final class Coordinator { var data: Data? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data)
        context.coordinator.data = data
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {
        if context.coordinator.data != data {
            uiView.document = PDFDocument(data: data)
            context.coordinator.data = data
        }
    }
}

/// A4 with fixed print colors, measured cells and repeating column headings.
/// All prices use the saved order currency. Vietnamese USD PDFs show base-currency conversion.
enum OrderPDF {
    static func make(order: TradeOrder, status: String, language: OrderPDFLanguage = .vietnamese, baseCurrency: String = "CNY") -> Data {
        let layout = Layout(order: order, status: status, language: language, baseCurrency: baseCurrency)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "\(language.text("Giá đơn hàng", "订单价格")) \(order.number)",
                               kCGPDFContextCreator as String: "Sổ Xuất Nhập"]
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format)
            .pdfData { context in layout.render(in: context) }
    }

    private final class Layout {
        let order: TradeOrder
        let status: String
        let language: OrderPDFLanguage
        let baseCurrency: String
        let ink = UIColor(red: 0.10, green: 0.17, blue: 0.22, alpha: 1)
        let green = UIColor(red: 0.03, green: 0.34, blue: 0.29, alpha: 1)
        let muted = UIColor(red: 0.40, green: 0.46, blue: 0.49, alpha: 1)
        let pale = UIColor(red: 0.94, green: 0.97, blue: 0.96, alpha: 1)
        let widths: [CGFloat] = [30, 174, 43, 62, 99, 115]
        let headerHeight: CGFloat = 30
        var y: CGFloat = 0
        var page = 0
        var context: UIGraphicsPDFRendererContext!
        let bottom: CGFloat = 780

        init(order: TradeOrder, status: String, language: OrderPDFLanguage, baseCurrency: String) {
            self.order = order
            self.status = status
            self.language = language
            self.baseCurrency = baseCurrency
        }

        func attributes(size: CGFloat, bold: Bool = false, color: UIColor? = nil,
                        alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineSpacing = 2
            let font = bold ? UIFont.systemFont(ofSize: size, weight: .semibold)
                            : UIFont.systemFont(ofSize: size)
            return [.font: font, .foregroundColor: color ?? ink, .paragraphStyle: paragraph]
        }

        func height(_ text: String, width: CGFloat, style: [NSAttributedString.Key: Any]) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            return ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil).height)
        }

        // Numeric cells fit their full value on one line, including 9-digit quantities.
        func numericStyle(_ value: String, width: CGFloat, bold: Bool) -> [NSAttributedString.Key: Any] {
            let font = UIFont.monospacedDigitSystemFont(ofSize: 9, weight: bold ? .semibold : .regular)
            let measured = (value as NSString).size(withAttributes: [.font: font]).width
            let fittedFont = font.withSize(9 * min(1, (width - 1) / max(1, measured)))
            var style = attributes(size: fittedFont.pointSize, bold: bold, alignment: .right)
            style[.font] = fittedFont
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            paragraph.lineBreakMode = .byClipping
            style[.paragraphStyle] = paragraph
            return style
        }

        func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat,
                  style: [NSAttributedString.Key: Any]) {
            (value as NSString).draw(with: CGRect(x: x, y: y, width: width,
                height: height(value, width: width, style: style) + 2),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil)
        }

        func fill(_ rect: CGRect, color: UIColor) {
            color.setFill()
            UIBezierPath(rect: rect).fill()
        }

        func tableGrid(top: CGFloat, height: CGFloat, header: Bool = false) {
            let color = header
                ? UIColor(red: 0.48, green: 0.67, blue: 0.61, alpha: 1)
                : UIColor(red: 0.65, green: 0.74, blue: 0.71, alpha: 1)
            color.setStroke()
            let path = UIBezierPath(rect: CGRect(x: 36, y: top, width: 523, height: height))
            var x: CGFloat = 36
            for width in widths.dropLast() {
                x += width
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: top + height))
            }
            path.lineWidth = 0.65
            path.stroke()
        }

        func headerText(_ value: String, x: CGFloat, width: CGFloat, alignment: NSTextAlignment) {
            var size: CGFloat = 8
            while size > 5 && (value as NSString).size(withAttributes: attributes(size: size, bold: true)).width > width {
                size -= 0.25
            }
            text(value, x: x, y: y + 9, width: width,
                 style: attributes(size: size, bold: true, color: .white, alignment: alignment))
        }

        func beginPage(table: Bool = false) {
            context.beginPage()
            page += 1
            text(order.number, x: 350, y: 27, width: 209,
                 style: attributes(size: 10, color: muted, alignment: .right))
            fill(CGRect(x: 36, y: 802, width: 523, height: 0.5), color: .lightGray)
            text("\(order.number) · \(language.text("Giá đơn hàng", "订单价格")) · \(language.currencyLabel(order.currency))", x: 36, y: 811, width: 440,
                 style: attributes(size: 8, color: muted))
            text(language.text("Trang \(page)", "第 \(page) 页"), x: 490, y: 811, width: 69,
                 style: attributes(size: 8, color: muted, alignment: .right))
            y = 60
            if table { tableHeader() }
        }

        func tableHeader() {
            fill(CGRect(x: 36, y: y, width: 523, height: headerHeight), color: green)
            let labels = [language.text("STT", "序号"), language.text("HÀNG HÓA / MÃ HÀNG", "商品 / 编码"),
                          language.text("ĐVT", "单位"), language.text("SL", "数量"),
                          language.text("ĐƠN GIÁ", "单价") + " (\(language.currencyLabel(order.currency)))",
                          language.text("THÀNH TIỀN", "金额") + " (\(language.currencyLabel(order.currency)))"]
            var x: CGFloat = 36
            for index in labels.indices {
                let padding: CGFloat = index == 0 ? 3 : 7
                headerText(labels[index], x: x + padding, width: widths[index] - padding * 2,
                           alignment: index >= 3 ? .right : .left)
                x += widths[index]
            }
            tableGrid(top: y, height: headerHeight, header: true)
            y += headerHeight
        }

        // Split exceptionally long names/notes without dropping text or cutting a glyph.
        func prefixFitting(_ value: String, width: CGFloat, available: CGFloat,
                           style: [NSAttributedString.Key: Any]) -> String {
            if height(value, width: width, style: style) <= available { return value }
            let characters = Array(value)
            var low = 0
            var high = characters.count
            while low < high {
                let middle = (low + high + 1) / 2
                if height(String(characters.prefix(middle)), width: width, style: style) <= available {
                    low = middle
                } else { high = middle - 1 }
            }
            return String(characters.prefix(low))
        }

        func block(_ value: String, style: [NSAttributedString.Key: Any]) {
            var remaining = value
            while !remaining.isEmpty {
                if bottom - y < 28 { beginPage() }
                let part = prefixFitting(remaining, width: 523, available: bottom - y - 4, style: style)
                guard !part.isEmpty else { beginPage(); continue }
                text(part, x: 36, y: y, width: 523, style: style)
                y += height(part, width: 523, style: style) + 8
                remaining.removeFirst(part.count)
                if !remaining.isEmpty { beginPage() }
            }
        }

        func row(_ cells: [String], index: Int) {
            let styles = cells.indices.map {
                $0 == 0 || $0 >= 3
                    ? numericStyle(cells[$0], width: widths[$0] - 14, bold: $0 == 5)
                    : attributes(size: 10)
            }
            let fullHeight = max(38, cells.indices.map {
                height(cells[$0], width: widths[$0] - 14, style: styles[$0]) + 18
            }.max() ?? 38)
            let freshRowSpace = bottom - 60 - headerHeight
            if (fullHeight <= freshRowSpace && y + fullHeight > bottom) || bottom - y < 38 {
                beginPage(table: true)
            }
            var remaining = cells
            repeat {
                let available = bottom - y - 18
                let parts = remaining.indices.map {
                    prefixFitting(remaining[$0], width: widths[$0] - 14, available: available, style: styles[$0])
                }
                let rowHeight = max(38, parts.indices.map {
                    height(parts[$0], width: widths[$0] - 14, style: styles[$0]) + 18
                }.max() ?? 38)
                fill(CGRect(x: 36, y: y, width: 523, height: rowHeight), color: index.isMultiple(of: 2) ? pale : .white)
                var x: CGFloat = 36
                for column in parts.indices {
                    text(parts[column], x: x + 7, y: y + 9, width: widths[column] - 14, style: styles[column])
                    remaining[column].removeFirst(parts[column].count)
                    x += widths[column]
                }
                tableGrid(top: y, height: rowHeight)
                y += rowHeight
                if remaining.contains(where: { !$0.isEmpty }) { beginPage(table: true) }
            } while remaining.contains(where: { !$0.isEmpty })
        }

        func render(in context: UIGraphicsPDFRendererContext) {
            self.context = context
            beginPage()
            block(order.side == .purchase ? language.text("ĐƠN ĐẶT MUA", "采购订单") : language.text("ĐƠN ĐẶT BÁN", "销售订单"),
                  style: attributes(size: 25, bold: true, color: green))
            y += 6
            let partnerLabel = language.text(order.side.partnerLabel, order.side == .purchase ? "供应商" : "客户")
            block("\(partnerLabel): \(order.partnerName)", style: attributes(size: 12, bold: true))
            let date = order.createdAt.formatted(Date.FormatStyle(date: .numeric, time: .shortened, locale: language.locale))
            block("\(language.text("Ngày lập", "日期")): \(date) · \(language.text("Trạng thái", "状态")): \(language.status(status))", style: attributes(size: 10, color: muted))
            if language == .chinese {
                block("币种: \(language.currencyLabel(order.currency))", style: attributes(size: 10, color: muted))
            } else if order.currency != baseCurrency {
                block("Tiền tệ: \(order.currency) · Tỷ giá: 1 \(order.currency) = \(number(order.rate)) \(baseCurrency)",
                      style: attributes(size: 10, color: muted))
            } else {
                block("Tiền tệ: \(order.currency)", style: attributes(size: 10, color: muted))
            }
            y += 10
            if bottom - y < 90 { beginPage() }
            tableHeader()
            for (index, line) in order.lines.enumerated() {
                row([String(index + 1), "\(language.productName(line))\n\(line.productCode)", language.unit(line.unitName),
                     String(line.quantity), number(line.unitPrice), number(line.amountInCurrency)], index: index)
            }
            if bottom - y < 110 { beginPage() }
            y += 16
            fill(CGRect(x: 36, y: y, width: 523, height: 44), color: green)
            text(language.text("TỔNG GIÁ TRỊ", "订单总额"), x: 49, y: y + 15, width: 150,
                 style: attributes(size: 10, bold: true, color: .white))
            let total = number(order.totalInCurrency) + " " + language.currencyLabel(order.currency)
            var totalSize: CGFloat = 15
            while totalSize > 9 && height(total, width: 341,
                style: attributes(size: totalSize, bold: true)) > 22 { totalSize -= 0.5 }
            text(total, x: 205, y: y + 12, width: 341,
                 style: attributes(size: totalSize, bold: true, color: .white, alignment: .right))
            y += 55
            if language == .vietnamese && order.currency != baseCurrency {
                block("Tổng quy đổi: \(number(order.total)) \(baseCurrency)", style: attributes(size: 10, color: muted, alignment: .right))
            }
            if !order.memo.isEmpty {
                if bottom - y < 65 { beginPage() }
                y += 10
                block(language.text("GHI CHÚ", "备注"), style: attributes(size: 9, bold: true, color: green))
                block(order.memo, style: attributes(size: 10))
            }
            if order.cancellation != nil {
                block(language.text("Đơn đã hủy phần chưa thực hiện. Giá trị trên là giá trị đơn ban đầu.",
                                    "订单未执行部分已取消。以上金额为原订单总额。"),
                      style: attributes(size: 10, bold: true, color: green))
            }
        }

        func number(_ value: Decimal) -> String {
            value.formatted(.number.locale(language.locale).precision(.fractionLength(0...10)))
        }
    }
}
