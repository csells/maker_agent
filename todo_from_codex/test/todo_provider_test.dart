import 'package:test/test.dart';

// Adjust the relative import below if your TodoProvider lives elsewhere.
import '../lib/todo_provider.dart';

void main() {
  group('TodoProvider', () {
    late TodoProvider provider;

    setUp(() {
      provider = TodoProvider();
    });

    test('adds a todo', () {
      provider.addTodo('Buy milk');

      expect(provider.todos.length, 1);
      expect(provider.todos.first.title, equals('Buy milk'));
      expect(provider.todos.first.completed, isFalse);
    });

    test('toggles a todo\'s completed status', () {
      provider.addTodo('Write tests');
      final String id = provider.todos.first.id;

      // Toggle once – should be completed
      provider.toggleTodo(id);
      expect(provider.todos.first.completed, isTrue);

      // Toggle again – should be active
      provider.toggleTodo(id);
      expect(provider.todos.first.completed, isFalse);
    });

    test('deletes a todo', () {
      provider.addTodo('Delete me');
      final String id = provider.todos.first.id;

      provider.deleteTodo(id);
      expect(provider.todos, isEmpty);
    });

    test('filters todos correctly', () {
      // Add two todos – mark one as completed.
      provider.addTodo('Active task');
      provider.addTodo('Completed task');
      final String completedId = provider.todos[1].id;
      provider.toggleTodo(completedId);

      // Completed filter
      provider.setFilter(Filter.completed);
      final completed = provider.todos;
      expect(completed.length, 1);
      expect(completed.first.completed, isTrue);

      // Active filter
      provider.setFilter(Filter.active);
      final active = provider.todos;
      expect(active.length, 1);
      expect(active.first.completed, isFalse);

      // All filter
      provider.setFilter(Filter.all);
      expect(provider.todos.length, 2);
    });
  });
}