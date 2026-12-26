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

struct GroupTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PanelRow<Trailing: View, Detail: View>: View {
    let title: String
    var context: String?
    var line: String?
    var extra: String?
    var note: String?
    var noteHelp = ""
    let isExpanded: Bool
    let focus: FocusState<AnyHashable?>.Binding
    let id: AnyHashable
    let toggle: () -> Void
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let detail: Detail
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Button(action: animate) { summary }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([title, context, line, note, extra].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityValue(isExpanded ? L("Expanded") : L("Collapsed"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, toggle)
                trailing
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .rowFocus(focus, id: id, activate: animate)
            if isExpanded {
                VStack(alignment: .leading, spacing: 10) { detail }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(isExpanded ? 0.07 : isHovered ? 0.05 : 0))
        }
        .onHover { isHovered = $0 }
        .id(id)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).fontWeight(.medium).truncationMode(.middle).layoutPriority(1)
                if let context { Text(context).foregroundStyle(.secondary).truncationMode(.middle) }
            }
            Group {
                if line != nil || note != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let line { Text(line).truncationMode(.tail) }
                        if let note {
                            Spacer(minLength: 0)
                            Text(note).monospacedDigit().layoutPriority(1).help(noteHelp)
                        }
                    }
                }
                if let extra { Text(extra).monospacedDigit().truncationMode(.middle) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func animate() { withAnimation(reducesMotion ? nil : .snappy(duration: 0.2)) { toggle() } }
}

struct PathText: View {
    let path: String

    var body: some View {
        Text((path as NSString).abbreviatingWithTildeInPath)
            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path).textSelection(.enabled)
    }
}

extension View {
    @MainActor
    func onReveal(_ model: WorkModel, reader: ScrollViewProxy, focus: FocusState<AnyHashable?>.Binding) -> some View {
        onChange(of: model.revealed, initial: true) { _, revealed in
            guard let revealed else { return }
            Task {
                reader.scrollTo(revealed)
                focus.wrappedValue = revealed
                model.finishReveal()
            }
        }
    }

    func rowFocus(_ focus: FocusState<AnyHashable?>.Binding, id: AnyHashable, activate: (() -> Void)?) -> some View {
        func press() -> KeyPress.Result {
            activate?()
            return activate == nil ? .ignored : .handled
        }
        return overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(focus.wrappedValue == id ? 1 : 0)
                .allowsHitTesting(false)
        }
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: id)
        .onKeyPress(.return) { press() }
        .onKeyPress(.space) { press() }
    }

    func arrowKeys(over ids: [AnyHashable], focus: FocusState<AnyHashable?>.Binding) -> some View {
        func move(_ step: Int) -> KeyPress.Result {
            guard !ids.isEmpty else { return .ignored }
            let index = focus.wrappedValue.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
            focus.wrappedValue = ids[min(max(index, 0), ids.count - 1)]
            return .handled
        }
        let whole = AnyHashable("whole list")
        return focusable()
            .focusEffectDisabled()
            .focused(focus, equals: whole)
            .onAppear { if focus.wrappedValue == nil { focus.wrappedValue = whole } }
            .onKeyPress(.downArrow) { move(1) }.onKeyPress(.upArrow) { move(-1) }
    }
}
