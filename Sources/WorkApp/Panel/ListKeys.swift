import SwiftUI

struct FocusKeeper {
    private(set) var ids: [AnyHashable]
    private(set) var held: AnyHashable?

    init(ids: [AnyHashable] = []) { self.ids = ids }

    mutating func focused(_ id: AnyHashable?, among current: [AnyHashable]) {
        if let id { held = current.contains(id) ? id : nil } else if current == ids { held = nil }
    }

    mutating func changed(to fresh: [AnyHashable]) -> AnyHashable? {
        defer { ids = fresh }
        guard let known = held else { return nil }
        if !fresh.contains(known) {
            let left = Set(fresh)
            let index = ids.firstIndex(of: known) ?? 0
            held = ids.dropFirst(index).first(where: left.contains) ?? ids.prefix(index).last(where: left.contains)
        }
        return held
    }
}

struct ListKeys: ViewModifier {
    static let whole = AnyHashable("whole list")
    let ids: [AnyHashable]
    let focus: FocusState<AnyHashable?>.Binding
    let actions: (AnyHashable) -> [RowAction]
    @State private var keeper = FocusKeeper()

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused(focus, equals: Self.whole)
            .onAppear {
                keeper = FocusKeeper(ids: ids)
                if focus.wrappedValue == nil { focus.wrappedValue = Self.whole }
            }
            .onKeyPress(.downArrow) { move(1) }
            .onKeyPress(.upArrow) { move(-1) }
            .onChange(of: focus.wrappedValue) { _, id in keeper.focused(id, among: ids) }
            .onChange(of: ids) { _, fresh in
                guard let target = keeper.changed(to: fresh) else { return }
                Task { if focus.wrappedValue != target { focus.wrappedValue = target } }
            }
            .background {
                if let id = focus.wrappedValue, id != Self.whole {
                    ForEach(actions(id)) { action in
                        if let key = action.key { Button("", action: action.run).keyboardShortcut(key) }
                    }
                    .opacity(0)
                    .accessibilityHidden(true)
                }
            }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !ids.isEmpty else { return .ignored }
        let index = focus.wrappedValue.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        focus.wrappedValue = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }
}

extension View {
    func listKeys(
        over ids: [AnyHashable], focus: FocusState<AnyHashable?>.Binding, actions: @escaping (AnyHashable) -> [RowAction]
    ) -> some View {
        modifier(ListKeys(ids: ids, focus: focus, actions: actions))
    }
}
