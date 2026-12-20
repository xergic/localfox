import LocalfoxKit
import SwiftUI

struct TableSort: Equatable {
    enum Column: CaseIterable {
        case service, domain, port, state, response

        var title: String {
            switch self {
            case .service: String(localized: "Service", comment: "Dashboard table column header")
            case .domain: String(localized: "Domain", comment: "Dashboard table column header")
            case .port: String(localized: "Port", comment: "Dashboard table column header")
            case .state: String(localized: "State", comment: "Dashboard table column header")
            case .response: String(localized: "Response", comment: "Dashboard table column header")
            }
        }

        /// Nil takes the space that is left.
        var width: CGFloat? {
            switch self {
            case .service: 190
            case .domain: nil
            case .port: 66
            case .state: 112
            case .response: 92
            }
        }
    }

    var column: Column
    var ascending = true

    /// Ascending, descending, then back to the order projects were added in.
    static func next(_ current: TableSort?, clicking column: Column) -> TableSort? {
        guard let current, current.column == column else { return TableSort(column: column) }
        return current.ascending ? TableSort(column: column, ascending: false) : nil
    }
}

@MainActor
extension AppState {
    /// Rows with no value go last in both directions.
    func sorted(_ listings: [ServiceListing], by sort: TableSort?) -> [ServiceListing] {
        guard let sort else { return listings }
        func key(_ listing: ServiceListing) -> String? {
            let service = listing.service
            return switch sort.column {
            case .service: service.name
            case .domain: service.domain.value
            case .port: status(of: service).port.map(String.init)
            case .state: status(of: service).title
            case .response: status(of: service).isRunning ? lastResponses.entries[service.id].map { String($0.status) } : nil
            }
        }
        return listings.sorted { first, second in
            guard let lhs = key(first) else { return false }
            guard let rhs = key(second) else { return true }
            let order = lhs.localizedStandardCompare(rhs)
            return order == (sort.ascending ? .orderedAscending : .orderedDescending)
        }
    }
}

struct ServiceTableHeader: View {
    @Binding var sort: TableSort?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(TableSort.Column.allCases, id: \.self) { column in
                Button {
                    sort = TableSort.next(sort, clicking: column)
                } label: {
                    HStack(spacing: 3) {
                        Text(column.title)
                        if let sort, sort.column == column {
                            Image(systemName: sort.ascending ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(AppControlStyle())
                .tableCell(column)
                .accessibilityLabel("Sort by \(column.title)")
                .accessibilityValue(sort?.column == column ? (sort?.ascending == true ? "Ascending" : "Descending") : "")
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 19)
        .frame(height: 28)
    }
}

struct ServiceTableRow: View {
    let listing: ServiceListing
    let isSelected: Bool
    let isStriped: Bool
    @State private var isHovering = false

    @Environment(AppState.self) private var state

    var body: some View {
        let service = listing.service
        let status = state.status(of: service)
        let fill = isHovering ? Theme.cardHover : isStriped ? Theme.card : .clear
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                ServiceIconView(type: service.framework, isPortRoute: service.kind == .portRoute, size: 16)
                Text(service.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                ShareBadge(tunnel: state.tunnel(of: service), isSelected: isSelected, showsWord: false)
                if let checkout = listing.checkout {
                    HStack(spacing: 2) {
                        Image(systemName: "arrow.triangle.branch")
                        Text(checkout.label).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.lfCaption)
                    .foregroundStyle(isSelected ? Theme.onAccent : Theme.secondaryText)
                    .help(checkout.directory.path)
                }
            }
            .tableCell(.service)

            Text(service.domain.value)
                .lineLimit(1)
                .help(service.domain.value)
                .tableCell(.domain)

            Text(status.port.map(String.init) ?? "–")
                .fontWeight(.medium)
                .monospacedDigit()
                .tableCell(.port)

            label(status.title, color: status == .stopped || status.isWaiting ? Theme.secondaryText : status.tint)
                .tableCell(.state)

            response(status).tableCell(.response)
        }
        .font(.system(size: 13))
        .foregroundStyle(isSelected ? Theme.onAccent : Theme.primaryText)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(isSelected ? Theme.selectedRow : fill, in: .row)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .padding(.horizontal, 9)
        .opacity(status == .stopping ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func label(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            StateDot(color: isSelected ? Theme.onAccent : color)
            Text(text)
                .foregroundStyle(isSelected ? Theme.onAccent : color)
                .lineLimit(1)
        }
        .font(.system(size: 12.5))
    }

    @ViewBuilder
    private func response(_ status: ServiceStatus) -> some View {
        if status.isRunning, let entry = state.lastResponses.entries[listing.id] {
            label(ResponseText.short(entry), color: entry.statusClass.tint)
                .help(ResponseText.detail(entry))
        } else {
            Text("–").foregroundStyle(isSelected ? Theme.onAccent : Theme.tertiaryText)
        }
    }
}

private extension View {
    @ViewBuilder
    func tableCell(_ column: TableSort.Column) -> some View {
        if let width = column.width {
            frame(width: width, alignment: .leading)
        } else {
            frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
        }
    }
}
