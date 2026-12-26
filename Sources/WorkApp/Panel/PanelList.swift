import SwiftUI

struct PanelList<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 200

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, 480))
    }
}

struct LinkedRow<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let context: String?
    let detail: String
    let path: String
    let open: (() -> Void)?
    let focus: FocusState<AnyHashable?>.Binding
    let id: AnyHashable
    @ViewBuilder let trailing: Trailing
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let open {
                Button(action: open) { summary }.buttonStyle(.plain).accessibilityHint(L("Shows its branch"))
            } else {
                summary.accessibilityElement(children: .combine)
            }
            trailing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(isHovered && open != nil ? 0.05 : 0)) }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(focus.wrappedValue == id ? 1 : 0)
        }
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: id)
        .onKeyPress(.return) { activate() }
        .onKeyPress(.space) { activate() }
        .onHover { isHovered = $0 }
        .help((path as NSString).abbreviatingWithTildeInPath)
    }

    private func activate() -> KeyPress.Result {
        guard let open else { return .ignored }
        open()
        return .handled
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(tint).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).fontWeight(.semibold).truncationMode(.middle).layoutPriority(1)
                    if let context { Text(context).foregroundStyle(.secondary).truncationMode(.middle) }
                }
                Text(detail).font(.subheadline).foregroundStyle(.secondary).truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

extension View {
    func arrowKeys<ID: Hashable>(over ids: [ID], focus: FocusState<ID?>.Binding) -> some View {
        func move(_ step: Int) -> KeyPress.Result {
            guard !ids.isEmpty else { return .ignored }
            let index = focus.wrappedValue.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
            focus.wrappedValue = ids[min(max(index, 0), ids.count - 1)]
            return .handled
        }
        return onKeyPress(.downArrow) { move(1) }.onKeyPress(.upArrow) { move(-1) }
    }
}
