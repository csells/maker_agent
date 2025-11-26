import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/todo.dart';

/// Filter options for displaying todos in the UI.
enum TodoFilter { all, active, completed }

/// A [ChangeNotifier] that manages a list of [Todo] items and exposes
/// helper CRUD methods for the UI to interact with.
class TodoProvider extends ChangeNotifier {
  /// Internal, private state of todos.
  final List<Todo> _items = [];

  /// Current filter applied to the todos list.
  TodoFilter _currentFilter = TodoFilter.all;

  /// Getter for [_currentFilter].
  TodoFilter get currentFilter => _currentFilter;

  /// Updates the [currentFilter] and notifies listeners if it changes.
  void setFilter(TodoFilter filter) {
    if (_currentFilter != filter) {
      _currentFilter = filter;
      notifyListeners();
    }
  }

  /// Key used to store todos in [SharedPreferences].
  static const String _storageKey = 'todos';

  /// Creates a [TodoProvider] and immediately attempts to hydrate the in-memory
  /// list from persisted storage.
  TodoProvider() {
    // Fire-and-forget; once the asynchronous read completes the listeners will
    // be notified so the UI can update.
    loadTodos();
  }

  /// Unmodifiable view of the todos.
  List<Todo> get items => List.unmodifiable(_items);

  /// Reads the stored JSON list from [SharedPreferences] and populates [_items].
  /// If no data is found the method silently exits.
  Future<void> loadTodos() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(_storageKey);
    if (jsonString == null) return;

    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        _items
          ..clear()
          ..addAll(decoded.map<Todo>((e) => Todo.fromJson(e as Map<String, dynamic>)));
        notifyListeners();
      }
    } catch (_) {
      // If parsing fails we ignore the stored value to avoid crashing the app.
    }
  }

  /// Saves current todo list to local storage.
  Future<void> saveTodos() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_items.map((t) => t.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  /// Adds a new [todo] to the list and notifies listeners.
  void add(Todo todo) {
    _items.add(todo);
    saveTodos();
    notifyListeners();
  }

  /// Toggles the completion state of the [Todo] with the given [id].
  void toggle(String id) {
    final index = _items.indexWhere((t) => t.id == id);
    if (index != -1) {
      final current = _items[index];
      _items[index] = current.copyWith(isCompleted: !current.isCompleted);
      saveTodos();
      notifyListeners();
    }
  }

  /// Deletes the [Todo] matching the provided [id] and notifies listeners.
  void delete(String id) {
    _items.removeWhere((t) => t.id == id);
    saveTodos();
    notifyListeners();
  }

  /// Clears all todos.
  void clear() {
    _items.clear();
    saveTodos();
    notifyListeners();
  }
}
