import Foundation

/// Linear undo/redo history with a bounded number of steps.
struct EditHistory<State> {
    private(set) var current: State
    private var undoStack: [State] = []
    private var redoStack: [State] = []
    let limit: Int

    init(_ initial: State, limit: Int = 20) {
        current = initial
        self.limit = max(1, limit)
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var stepCount: Int { undoStack.count }

    mutating func push(_ state: State) {
        undoStack.append(current)
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        current = state
        redoStack.removeAll()
    }

    @discardableResult mutating func undo() -> State? {
        guard let prev = undoStack.popLast() else { return nil }
        redoStack.append(current)
        current = prev
        return prev
    }

    @discardableResult mutating func redo() -> State? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        current = next
        return next
    }

    mutating func reset(to state: State) {
        undoStack.removeAll(); redoStack.removeAll(); current = state
    }
}
