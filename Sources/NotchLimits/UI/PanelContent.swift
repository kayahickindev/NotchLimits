import SwiftUI

@MainActor
struct PanelContent: View {
    @ObservedObject var store: UsageStore
    let tokens: TokenStore
    var onQuit: () -> Void = {}
    var width: CGFloat = 396
    var notchHeight: CGFloat = 32
    var maxBodyHeight: CGFloat = 560
    var scrollsList = true
    @State private var settings = DashboardPreferences.load()

    static let columnGap: CGFloat = 8
    static let columnHeading: CGFloat = 39
    static let footerHeight: CGFloat = 36
    static let listHeading: CGFloat = 28
    static func openWidth(notchWidth: CGFloat, columns: Int) -> CGFloat {
        let count = CGFloat(max(1, columns))
        return max(395, notchWidth + 210) * count + columnGap * (count - 1)
    }

    static func fixedHeight(columns: Int, mode: DashboardPreferences.Mode) -> CGFloat {
        DashboardToolbar.height(columns: columns) + columnHeading + listHeading + footerHeight
            + (mode == .capacity ? CapacitySummary.height : ResetTimeline.height)
    }

    static func estimatedHeight(store: UsageStore) -> CGFloat {
        let mode = DashboardPreferences.load().mode
        let rows = mode == .capacity
            ? CGFloat(store.listRowCount) * AccountRow.height
            : CGFloat(store.visibleColumns.map { column in
                column.accounts.reduce(0) { $0 + ($1.bankedResets?.count ?? 0) }
            }.max() ?? 0) * ResetRow.height
        return fixedHeight(columns: store.columnCount, mode: mode) + rows
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                let now = max(context.date, Date())
                let total = BankedTotal(accounts: store.accounts, now: now)
                VStack(spacing: 0) {
                    DashboardToolbar(settings: $settings, tokens: tokens, total: total,
                                     columns: store.columnCount, lastUpdated: store.lastUpdated,
                                     refresh: store.refreshNow, quit: onQuit)
                    if store.accounts.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "person.2").font(.system(size: 24))
                            Text(store.lastUpdated == nil && store.fetchError == nil ? "Checking accounts…" : "No accounts available")
                            Text("Check your cswap logins, then refresh.")
                                .font(.system(size: 11)).foregroundStyle(Ink.secondary)
                        }.frame(height: 184)
                    } else {
                        columns(now: now)
                    }
                    footer(now: now, total: total)
                }
            }
        }
        .padding(.top, notchHeight)
        .frame(width: width)
        .fontDesign(.rounded)
        .foregroundStyle(Ink.primary)
        .onChange(of: settings) { _, next in next.save() }
    }

    private func columns(now: Date) -> some View {
        let groups = store.visibleColumns
        let columnWidth = (width - CGFloat(groups.count - 1) * Self.columnGap) / CGFloat(groups.count)
        let fixed = Self.fixedHeight(columns: groups.count, mode: settings.mode)
        let listCap = max(60, maxBodyHeight - fixed)
        return HStack(alignment: .top, spacing: Self.columnGap) {
            ForEach(groups, id: \.kind) { group in
                DashboardGroup(kind: group.kind, column: DashboardColumn(accounts: group.accounts, now: now),
                               single: groups.count == 1, settings: $settings, switching: store.switchingAccount,
                               switchTo: { store.switchTo(accountNumber: $0) }, cap: listCap, scrolls: scrollsList)
                .frame(width: columnWidth)
            }
        }
    }

    private func footer(now: Date, total: BankedTotal) -> some View {
        let compact = store.columnCount == 1
        let next = store.accounts.filter { $0.hasFreshUsage(at: now) }
            .flatMap { row in
                row.meters.compactMap { meter -> (AccountVM, String, Date)? in
                    guard let date = meter.resetsAt, date > now else { return nil }
                    return (row, meter.label, date)
                }
            }.min { $0.2 < $1.2 }
        let signIns = store.accounts.filter { $0.requiresSignIn(at: now) }.count
        let inventory = total.inventory
        return HStack(spacing: 8) {
            if let error = settings.errorText(store.fetchError) {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Ink.amber)
            } else if !store.accounts.isEmpty {
                let known = store.accounts.count - total.unknown
                Image(systemName: total.unknown == 0 ? "checkmark.circle.fill" : "info.circle")
                    .foregroundStyle(total.unknown == 0 ? Ink.mint : Ink.secondary)
                Text("\(known)/\(store.accounts.count) \(store.accounts.count == 1 ? "balance" : "balances") confirmed")
                if signIns > 0 {
                    Text("·").foregroundStyle(Ink.muted)
                    Text("\(signIns) sign-in\(signIns == 1 ? "" : "s") needed").foregroundStyle(Ink.amber)
                }
                if !compact && inventory.count > 0 {
                    Text("·").foregroundStyle(Ink.muted)
                    Text(inventory.breakdown).foregroundStyle(Ink.mint)
                        .help(inventory.detail)
                }
                Spacer()
                if !compact, let (row, label, date) = next {
                    Text("Next refill · \(row.name(privateMode: settings.privateMode)) · \(label) in \(Countdown.string(until: date, now: now))")
                        .truncationMode(.middle)
                }
            }
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(Ink.secondary)
        .lineLimit(1)
        .padding(.horizontal, 22)
        .frame(height: Self.footerHeight)
    }
}

private struct DashboardGroup: View {
    let kind: UsageStore.PanelColumn
    let column: DashboardColumn
    let single: Bool
    @Binding var settings: DashboardPreferences
    let switching: Int?
    let switchTo: (Int) -> Void
    let cap: CGFloat
    let scrolls: Bool
    @State private var selectedAccount: Int?
    @State private var selectedReset: ResetEvent.ID?

    private var total: BankedTotal { BankedTotal(accounts: column.accounts, now: column.now) }

    var body: some View {
        VStack(spacing: 0) {
            heading
            switch settings.mode {
            case .capacity: capacity
            case .resets: resets
            }
        }
        .padding(.horizontal, 12)
        .onChange(of: settings.range) { _, _ in selectedReset = nil }
        .onChange(of: settings.mode) { _, mode in
            if mode == .capacity { selectedReset = nil }
        }
    }

    private var balanceLabel: String {
        if total.unknown > 0 && total.count == 0 { return single ? "–" : "Unknown" }
        return single ? "\(total.count)\(total.unknown > 0 ? "+" : "")" : total.label
    }

    private var title: String {
        switch kind {
        case .codex: return "Codex"
        case .team: return "Claude Team"
        case .max: return column.accounts.allSatisfy { $0.planTier == "max" } ? "Claude Max" : "Claude"
        }
    }

    private var heading: some View {
        let status = total.expiringSoon > 0 ? Ink.amber : total.unknown > 0 && total.count == 0 ? Ink.secondary : Ink.mint
        return HStack(spacing: 7) {
            if kind == .codex {
                OpenAIMark().fill(Ink.primary).frame(width: 16, height: 16)
            } else {
                ClaudeSpark().fill(Ink.coral).frame(width: 16, height: 16)
            }
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Button {
                selectedReset = nil
                settings.range = .all
                settings.mode = .resets
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "ticket.fill").font(.system(size: 9))
                    Text(balanceLabel)
                }
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 7)
                .frame(height: 20)
                .foregroundStyle(status)
                .background(Capsule().fill(status.opacity(0.11)))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Show resets. \(total.count) confirmed. \(total.unknown) balances unavailable.")
            .help(total.expiringSoon > 0 ? "\(total.expiringSoon) expiring within 24 hours. View all resets." :
                  total.unknown == 0 ? "View all banked resets" : "Some balances are unavailable. View all confirmed resets.")
            Spacer(minLength: 3)
            if single {
                DashboardChoices(settings: $settings)
            } else {
                Text("\(column.accounts.count) account\(column.accounts.count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.muted)
            }
        }
        .padding(.horizontal, 3)
        .frame(height: PanelContent.columnHeading)
    }

    private var capacity: some View {
        let grid = CapacityGrid(column.accounts)
        let rows = column.ordered(by: settings.order)
        return VStack(spacing: 0) {
            CapacitySummary(column: column, privateMode: settings.privateMode, selection: $selectedAccount) {
                selectedReset = column.events(in: .all).first { $0.account.id == selectedAccount }?.id
                settings.mode = .resets
                settings.range = .all
            }
            grid.headings
            bounded(height: CGFloat(rows.count) * AccountRow.height) {
                ForEach(rows) { account in
                    AccountRow(account: account, grid: grid, now: column.now,
                               privateMode: settings.privateMode, selected: account.id == selectedAccount,
                               switching: switching,
                               select: { selectedAccount = account.id == selectedAccount ? nil : account.id },
                               onSwitch: { switchTo(account.id) })
                    .overlay(alignment: .top) { line }
                }
            }.id(settings.order)
        }
    }

    private var resets: some View {
        let all = column.events(in: .all)
        let rows = column.events(in: settings.range)
        let selected = rows.first { $0.id == selectedReset && $0.id != all.first?.id }
        let focused = selected ?? all.first
        return VStack(spacing: 0) {
            ResetTimeline(event: focused, now: column.now, privateMode: settings.privateMode,
                          followingSelection: selected != nil, clear: { selectedReset = nil }, total: total)
            HStack {
                Text(settings.range == .all ? "By expiration" :
                     settings.range == .day ? "Expiring in 24 hours" : "Expiring in 7 days")
                Spacer()
                if total.count > 0 {
                    Text("\(rows.reduce(0) { $0 + $1.grant.count }) of \(total.count)")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: PanelContent.listHeading)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Ink.secondary)
            if rows.isEmpty {
                HStack(spacing: 8) {
                    Text(all.isEmpty ? "No deadlines to show" : "No known expiries in this window")
                    if !all.isEmpty {
                        Button("Show all") { settings.range = .all }
                            .foregroundStyle(Ink.blue).buttonStyle(.plain)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Ink.secondary)
                .frame(maxWidth: .infinity, minHeight: ResetRow.height)
                .overlay(alignment: .top) { line }
            } else {
                bounded(height: CGFloat(rows.count) * ResetRow.height) {
                    ForEach(rows) { event in
                        ResetRow(event: event, now: column.now, privateMode: settings.privateMode,
                                 selected: event.id == focused?.id) {
                            selectedReset = focused?.id == event.id || all.first?.id == event.id ? nil : event.id
                        }
                        .overlay(alignment: .top) { line }
                    }
                }.id(settings.range)
            }
        }
    }

    private var line: some View {
        Rectangle().fill(Ink.hairline).frame(height: 0.7).padding(.horizontal, 8).allowsHitTesting(false)
    }

    @ViewBuilder
    private func bounded<Rows: View>(height: CGFloat, @ViewBuilder rows: () -> Rows) -> some View {
        if height > cap && scrolls {
            ScrollView(.vertical) { VStack(spacing: 0, content: rows) }.frame(height: cap)
        } else {
            VStack(spacing: 0, content: rows).frame(height: min(height, cap), alignment: .top).clipped()
        }
    }
}
