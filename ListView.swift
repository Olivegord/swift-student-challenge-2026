import SwiftUI

struct TodoItem: Identifiable, Equatable {
    let id = UUID()
    var title: String
}

@MainActor
final class TodoListViewModel: ObservableObject {
    @Published var activeTodos: [TodoItem]
    @Published var completedTodos: [TodoItem]
    let holdDuration: Double = 0.6
    
    init(active: [TodoItem] = [
        TodoItem(title: "Buy milk"),
        TodoItem(title: "Write report"),
        TodoItem(title: "Call mom"),
        TodoItem(title: "Workout"),
        TodoItem(title: "Plan weekend")
    ], completed: [TodoItem] = [
        TodoItem(title: "Walk the dog"),
        TodoItem(title: "Read a book")
    ]) {
        self.activeTodos = active
        self.completedTodos = completed
    }
    
    var summaryText: String {
        "Active \(activeTodos.count) • Completed \(completedTodos.count)"
    }
    
    func toggle(_ todo: TodoItem, isCompleted: Bool) {
        if isCompleted {
            undo(todo)
        } else {
            complete(todo)
        }
    }
    
    private func complete(_ todo: TodoItem) {
        guard let index = activeTodos.firstIndex(of: todo) else { return }
        withAnimation(.snappy) {
            let item = activeTodos.remove(at: index)
            completedTodos.insert(item, at: 0)
        }
    }
    
    private func undo(_ todo: TodoItem) {
        guard let index = completedTodos.firstIndex(of: todo) else { return }
        withAnimation(.snappy) {
            let item = completedTodos.remove(at: index)
            activeTodos.insert(item, at: 0)
        }
    }
}

struct ListView: View {
    @StateObject private var viewModel = TodoListViewModel()
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TodoSectionView(
                        todos: viewModel.activeTodos,
                        isCompleted: false,
                        holdDuration: viewModel.holdDuration
                    ) { todo in
                        viewModel.toggle(todo, isCompleted: false)
                    }
                    
                    Divider()
                    
                    TodoSectionView(
                        todos: viewModel.completedTodos,
                        isCompleted: true,
                        holdDuration: viewModel.holdDuration
                    ) { todo in
                        viewModel.toggle(todo, isCompleted: true)
                    }
                }
                .padding()
            }
            
            Text(viewModel.summaryText)
                .font(.subheadline)
                .padding(.vertical, 12)
        }
    }
}

private struct TodoSectionView: View {
    let todos: [TodoItem]
    let isCompleted: Bool
    let holdDuration: Double
    let onToggle: (TodoItem) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
           
            
            LazyVStack(spacing: 8) {
                ForEach(todos) { todo in
                    TodoCardView(
                        todo: todo,
                        isCompleted: isCompleted,
                        holdDuration: holdDuration,
                        onToggle: { onToggle(todo) }
                    )
                }
            }
        }
    }
}

private struct TodoCardView: View {
    let todo: TodoItem
    let isCompleted: Bool
    let holdDuration: Double
    let onToggle: () -> Void
    
    @GestureState private var isPressing = false
    
    @State private var showCompleted: Bool = false
    @State private var holdProgress: CGFloat = 0
    @State private var strikeProgress: CGFloat = 0
    @State private var iconScale: CGFloat = 1
    @State private var textWidth: CGFloat = 0
    
    private let popDuration: Double = 0.3
    private let strikeDuration: Double = 0.25
    
    private var contentColor: Color {
        showCompleted ? .secondary : .primary
    }
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: showCompleted ? "circle.fill" : "circle")
                .foregroundStyle(contentColor)
                .overlay(
                    Circle()
                        .fill(contentColor)
                        .scaleEffect(iconScale)
                )
            
            ZStack(alignment: .leading) {
                Text(todo.title)
                    .foregroundStyle(contentColor)
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { textWidth = proxy.size.width }
                                .onChange(of: proxy.size.width) { textWidth = $0 }
                        }
                    )
                
                GeometryReader { proxy in
                    Rectangle()
                        .fill(contentColor.opacity(0.7))
                        .frame(width: textWidth * strikeProgress, height: 1.5)
                        .offset(y: proxy.size.height / 2)
                        .animation(.easeInOut(duration: strikeDuration), value: strikeProgress)
                }
                .allowsHitTesting(false)
            }
        }
        
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .leading)),
                                removal: .opacity.combined(with: .move(edge: .trailing))))
        .simultaneousGesture(longPressGesture)
        .onAppear { reset(for: isCompleted) }
        .onChange(of: isCompleted) { reset(for: $0) }
        .onChange(of: isPressing, perform: updateHoldProgress)
    }
    
    private var longPressGesture: some Gesture {
        LongPressGesture(minimumDuration: holdDuration, maximumDistance: 44)
            .updating($isPressing) { value, state, _ in
                state = value
            }
            .onEnded { _ in
                performToggleAnimation()
            }
    }
    
    //holding down
    // holding down
    private func updateHoldProgress(_ pressing: Bool) {
        // If we already reached the hold target, don't shrink on release
        if !pressing && holdProgress >= 1 {
            return
        }
        
        let target: CGFloat = pressing ? 1 : 0
        withAnimation(.linear(duration: pressing ? holdDuration : 0.52)) {
            holdProgress = target
            iconScale = target
        }
    }

    
    private func reset(for completed: Bool) {
        showCompleted = completed
        holdProgress = 0
        strikeProgress = completed ? 1 : 0
        iconScale = 0
    }
    
   
    
    private func performToggleAnimation() {
        // Keep the hold filled once it completes
        holdProgress = 1


        withAnimation(.interpolatingSpring(duration: strikeDuration, bounce: 0.7)) {
            iconScale = 1.4
        }


        withAnimation(.easeInOut(duration: strikeDuration).delay(0.1)) {
            strikeProgress = isCompleted ? 0 : 1
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + popDuration * 4.3) {
            onToggle()
        }
    }

}

#Preview {
    ListView()
}
