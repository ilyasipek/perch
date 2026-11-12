import AppKit
import SwiftUI

private typealias Layout = NotchModel.List

/// The todo card's sizes. Tasks wrap onto as many lines as they need, so the open notch measures
/// them here to know its height.
extension NotchModel.List {
    static let todoFontSize: CGFloat = 12.5
    /// The handle, box and ✕ around the text, with the gaps between them.
    fileprivate static let todoGrip: CGFloat = 10
    fileprivate static let todoRemove: CGFloat = 18
    fileprivate static let todoGap: CGFloat = 8
    fileprivate static let todoRowLeading: CGFloat = 2
    fileprivate static let todoRowTrailing: CGFloat = 6

    private static var todoFont: NSFont { .monospacedSystemFont(ofSize: todoFontSize, weight: .regular) }

    static var todoBoxWidth: CGFloat {
        ceil(("[ ]" as NSString).size(withAttributes: [.font: todoFont]).width)
    }

    static func todoTextWidth(listWidth: CGFloat) -> CGFloat {
        // The card's side margins, then the list's.
        let row = listWidth - 2 * (rowInset - 4) - 2 * 4
        return row - todoRowLeading - todoGrip - todoGap - todoBoxWidth - todoGap - todoGap - todoRemove - todoRowTrailing
    }

    static func todoRowHeight(for title: String, listWidth: CGFloat) -> CGFloat {
        let line = textHeight("A", width: .greatestFiniteMagnitude)
        let text = textHeight(title, width: todoTextWidth(listWidth: listWidth))
        return todoRowHeight + max(0, text - line)
    }

    /// The tasks, scrolling past `todoMaxRowsHeight`.
    static func todoRowsHeight(_ titles: [String], listWidth: CGFloat) -> CGFloat {
        min(titles.reduce(0) { $0 + todoRowHeight(for: $1, listWidth: listWidth) }, todoMaxRowsHeight)
    }

    /// The whole card and the gap under it.
    static func todoHeight(titles: [String], listWidth: CGFloat) -> CGFloat {
        2 * todoCardPadding + todoHeaderHeight + todoRowsHeight(titles, listWidth: listWidth)
            + todoInputGap + todoInputHeight + todoBottomGap
    }

    private static func textHeight(_ text: String, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let bounds = ((text.isEmpty ? "A" : text) as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: todoFont]
        )
        return ceil(bounds.height)
    }
}

/// The todo list as a tile: a "TODO 1/4" header, the tasks with a drag handle, a [ ] / [✓] box
/// and ✕, then a field to type new tasks into. Return adds one.
struct TodoCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.agentListWidth) private var listWidth
    @FocusState private var inputFocused: Bool
    @State private var dragging: UUID?
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        VStack(spacing: 0) {
            header
            rows
            input.padding(.top, Layout.todoInputGap)
        }
        .padding(.vertical, Layout.todoCardPadding)
        .background(shape.fill(Color.white.opacity(0.06)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5))
        .padding(.horizontal, Layout.rowInset - 4)
    }

    private var header: some View {
        HStack {
            Text("TODO")
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Ink.secondary)
            Spacer()
            if !app.todos.items.isEmpty {
                Text("\(app.todos.doneCount)/\(app.todos.items.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Ink.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Layout.todoHeaderHeight)
    }

    @ViewBuilder
    private var rows: some View {
        let items = app.todos.items
        let heights = rowHeights
        let textWidth = Layout.todoTextWidth(listWidth: listWidth)
        let list = VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let offset = offset(at: index, of: item.id, heights: heights)
                TodoRow(item: item, textWidth: textWidth, height: heights[index], isDragging: dragging == item.id,
                        onDrag: { drag(item.id, $0) }, onDrop: drop)
                    .offset(y: offset)
                    .zIndex(dragging == item.id ? 1 : 0)
                    .animation(dragging == item.id ? nil : .snappy(duration: 0.2), value: offset)
            }
        }
        .padding(.horizontal, 4)

        if heights.reduce(0, +) > Layout.todoMaxRowsHeight {
            ScrollView { list }
                .scrollIndicators(.never)
                .frame(height: Layout.todoMaxRowsHeight)
        } else {
            list
        }
    }

    private var input: some View {
        @Bindable var todos = app.todos
        return HStack(spacing: 8) {
            Text("›")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(Palette.stayAwake)
            TextField("", text: $todos.draft, prompt: Text("add task").foregroundStyle(Ink.tertiary))
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Ink.primary)
                .focused($inputFocused)
                .onSubmit {
                    todos.add(todos.draft)
                    todos.draft = ""
                    inputFocused = true
                }
                .onExitCommand {
                    inputFocused = false
                    app.closeTransientUI()
                }
            Text("↩")
                .font(.system(size: 10.5))
                .foregroundStyle(Ink.tertiary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.separator, lineWidth: 1))
                .opacity(todos.draft.isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 10)
        .frame(height: Layout.todoInputHeight)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
        .padding(.horizontal, 8)
    }

    // MARK: Reordering

    private var rowHeights: [CGFloat] {
        app.todos.items.map { Layout.todoRowHeight(for: $0.title, listWidth: listWidth) }
    }

    /// Where the dragged row would land if dropped now: past each row whose middle it has crossed.
    private func dropIndex(from: Int, heights: [CGFloat]) -> Int {
        var to = from
        var passed: CGFloat = 0
        if dragOffset > 0 {
            while to + 1 < heights.count, dragOffset > passed + heights[to + 1] / 2 {
                passed += heights[to + 1]
                to += 1
            }
        } else {
            while to > 0, -dragOffset > passed + heights[to - 1] / 2 {
                passed += heights[to - 1]
                to -= 1
            }
        }
        return to
    }

    /// The dragged row follows the pointer; the rows it passes step aside to make room.
    private func offset(at index: Int, of id: UUID, heights: [CGFloat]) -> CGFloat {
        guard let dragging, let from = app.todos.items.firstIndex(where: { $0.id == dragging }) else { return 0 }
        if id == dragging { return dragOffset }
        let to = dropIndex(from: from, heights: heights)
        if from < to, index > from, index <= to { return -heights[from] }
        if to < from, index >= to, index < from { return heights[from] }
        return 0
    }

    private func drag(_ id: UUID, _ translation: CGFloat) {
        dragging = id
        dragOffset = translation
    }

    private func drop() {
        guard let dragging, let from = app.todos.items.firstIndex(where: { $0.id == dragging }) else { return }
        let to = dropIndex(from: from, heights: rowHeights)
        withAnimation(.snappy(duration: 0.2)) {
            app.todos.move(from: from, to: to)
            self.dragging = nil
            dragOffset = 0
        }
    }
}

private struct TodoRow: View {
    @Environment(AppModel.self) private var app
    let item: TodoItem
    let textWidth: CGFloat
    let height: CGFloat
    let isDragging: Bool
    let onDrag: (CGFloat) -> Void
    let onDrop: () -> Void

    @State private var isHovered = false

    var body: some View {
        // The handle, box and ✕ line up with the first line of the text.
        let line = Layout.todoRowHeight

        HStack(alignment: .top, spacing: Layout.todoGap) {
            GripDots()
                .foregroundStyle(isHovered || isDragging ? Ink.secondary : Ink.tertiary)
                .frame(width: Layout.todoGrip, height: line)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { onDrag($0.translation.height) }
                        .onEnded { _ in onDrop() }
                )
                .help("Drag to reorder")

            Button { app.todos.toggle(item.id) } label: {
                (Text("[") + (item.isDone ? Text("✓").foregroundColor(Palette.good).bold() : Text(" ")) + Text("]"))
                    .foregroundStyle(Ink.tertiary)
                    .frame(width: Layout.todoBoxWidth, height: line, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isDone ? "Mark as not done" : "Mark as done")

            Text(item.title)
                .foregroundStyle(item.isDone ? Ink.tertiary : Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: textWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .center)

            Button { withAnimation(.snappy(duration: 0.2)) { app.todos.remove(item.id) } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Ink.secondary)
                    .frame(width: Layout.todoRemove, height: line)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0.45)
            .help("Remove")
        }
        .font(.system(size: Layout.todoFontSize, design: .monospaced))
        .padding(.leading, Layout.todoRowLeading)
        .padding(.trailing, Layout.todoRowTrailing)
        .frame(height: height, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isDragging ? Color.white.opacity(0.1) : isHovered ? Ink.hover : .clear)
        )
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
    }
}

/// Six dots in two columns, the drag handle. (There's no such SF Symbol on macOS.)
private struct GripDots: View {
    var body: some View {
        Canvas { context, size in
            let dot: CGFloat = 2.2, gap: CGFloat = 2.4
            let width = 2 * dot + gap, height = 3 * dot + 2 * gap
            let origin = CGPoint(x: (size.width - width) / 2, y: (size.height - height) / 2)
            for column in 0..<2 {
                for row in 0..<3 {
                    let rect = CGRect(x: origin.x + CGFloat(column) * (dot + gap),
                                      y: origin.y + CGFloat(row) * (dot + gap), width: dot, height: dot)
                    context.fill(Path(ellipseIn: rect), with: .foreground)
                }
            }
        }
    }
}
