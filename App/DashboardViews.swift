
import SwiftUI
import TradeCore

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore
    @State private var entry: TradeEntry?

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var month: Date { Calendar.current.dateInterval(of: .month, for: .now)?.start ?? today }
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: today) ?? .now }

    var body: some View {
        let report = store.ledger.report(from: month, until: tomorrow)
        let debts = store.ledger.debts()
        let receivable = store.ledger.partners.filter { $0.side == .sale }.reduce(Decimal(0)) { $0 + max(0, debts[$1.id] ?? 0) }
        let payable = store.ledger.partners.filter { $0.side == .purchase }.reduce(Decimal(0)) { $0 + max(0, debts[$1.id] ?? 0) }
        let recent = Array(store.ledger.stock.reversed().filter { $0.cancellation == nil }.prefix(4))

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Tháng này", systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 0.61, green: 0.89, blue: 0.80))
                        .padding(.bottom, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Lợi nhuận gộp").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        Text(Theme.money(report.grossProfit, currency: store.ledger.baseCurrency))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.62)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Divider().overlay(.white.opacity(0.22))
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 22) {
                            heroMetric("Doanh thu thuần", report.revenue)
                            heroMetric("Giá vốn", report.cost)
                        }
                        VStack(alignment: .leading, spacing: 13) {
                            heroMetric("Doanh thu thuần", report.revenue)
                            heroMetric("Giá vốn", report.cost)
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(LinearGradient(colors: [Theme.hero, Color(red: 0.09, green: 0.33, blue: 0.27)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        metric("Phải thu", receivable, icon: "arrow.down.left")
                        metric("Phải trả", payable, icon: "arrow.up.right")
                    }
                    VStack(spacing: 12) {
                        metric("Phải thu", receivable, icon: "arrow.down.left")
                        metric("Phải trả", payable, icon: "arrow.up.right")
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Lập phiếu kho").font(.headline).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 12) {
                        shortcut("Nhập kho", icon: "tray.and.arrow.down", entry: .receive)
                        shortcut("Xuất kho", icon: "tray.and.arrow.up", entry: .ship)
                    }
                }

                NavigationLink {
                    ReportsView()
                } label: {
                    HStack(spacing: 12) {
                        EntryRow(title: "Báo cáo lợi nhuận", subtitle: "Doanh thu, giá vốn và chi phí theo kỳ", icon: "chart.bar.xaxis")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Phiếu kho gần đây").font(.headline).accessibilityAddTraits(.isHeader)
                    if recent.isEmpty {
                        EmptyState(title: "Chưa có phiếu kho", icon: "tray", detail: "Phiếu nhập, xuất và trả hàng sẽ xuất hiện ở đây.")
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 17))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(recent) { document in
                                NavigationLink {
                                    StockDetail(id: document.id)
                                } label: {
                                    EntryRow(title: document.partnerName,
                                             subtitle: document.kind.label + " · " + document.number, value: Theme.money(document.total, currency: store.ledger.baseCurrency),
                                             icon: document.kind.isInbound ? "tray.and.arrow.down" : "tray.and.arrow.up")
                                        .padding(12)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if document.id != recent.last?.id { Divider().padding(.leading, 60) }
                            }
                        }
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 17))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Sổ Xuất Nhập")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Cài đặt", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
            }
        }
        .sheet(item: $entry) { TradeEntryScreen(entry: $0) }
    }

    private func heroMetric(_ label: String, _ amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.78))
            Text(Theme.money(amount, currency: store.ledger.baseCurrency)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func metric(_ label: String, _ amount: Decimal, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(Theme.brand)
            Text(Theme.money(amount, currency: store.ledger.baseCurrency)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 17))
        .accessibilityElement(children: .combine)
    }

    private func shortcut(_ title: String, icon: String, entry: TradeEntry) -> some View {
        Button {
            self.entry = entry
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Theme.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.brand)
    }
}

struct ReportsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var start = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var end = Date.now

    var body: some View {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: start)
        let dayAfterEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) ?? end
        let report = store.ledger.report(from: startOfDay, until: dayAfterEnd)
        List {
            Section("Kỳ báo cáo") {
                DatePicker("Từ ngày", selection: $start, in: ...end, displayedComponents: .date)
                DatePicker("Đến ngày", selection: $end, in: startOfDay...Date.now, displayedComponents: .date)
            }
            Section {
                amount("Doanh thu thuần", report.revenue)
                amount("Giá vốn hàng bán", report.cost)
                amount("Lợi nhuận gộp", report.grossProfit, emphasis: true)
            } header: {
                Text("Mua bán")
            } footer: {
                Text("Doanh thu ghi theo ngày xuất kho hoặc lập hóa đơn bán. Phiếu xuất dùng giá vốn FIFO, hóa đơn bán dùng giá vốn từ hóa đơn mua. Phiếu khách trả hàng giảm doanh thu và hoàn lại giá vốn gốc.")
            }
            Section {
                amount("Thu vận hành", report.operatingIn)
                amount("Chi vận hành", report.operatingOut)
                amount("Kết quả sau thu chi vận hành", report.operatingResult, emphasis: true)
            } header: {
                Text("Vận hành")
            } footer: {
                Text("Kết quả = lợi nhuận gộp + thu vận hành − chi vận hành. Thanh toán công nợ và thu chi cá nhân chỉ đi vào dòng tiền.")
            }
            Section("Dòng tiền") {
                amount("Tổng thu", report.cashIn)
                amount("Tổng chi", report.cashOut)
                amount("Thu trừ chi", report.cashIn - report.cashOut, emphasis: true)
            }
        }
        .navigationTitle("Báo cáo lợi nhuận")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func amount(_ label: String, _ value: Decimal, emphasis: Bool = false) -> some View {
        LabeledContent(label) {
            Text(Theme.money(value, currency: store.ledger.baseCurrency))
                .fontWeight(emphasis ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(emphasis ? Theme.brand : .secondary)
        }
    }
}
