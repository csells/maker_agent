import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dialogs/add_todo_dialog.dart';

/// A simple home page that will eventually display a list of todos.
///
/// For now it only provides the surrounding Scaffold with an [AppBar]
/// and a placeholder body where the `ListView` of todos will live.
class HomePage extends StatelessWidget {
  const HomePage({Key? key}) : super(key: key);

  void _openAddTodoDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => const AddTodoDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todo List'),
        centerTitle: true,
      ),
      // Contains the filter selector row followed by the (placeholder) list view.
      body: Column(
        children: [
          const _FilterSelectorRow(),
          Expanded(
            // Build the list of todos coming from provider.filteredItems.
            child: Builder(
              builder: (context) {
                // Listen to the provider so the UI updates when the list changes.
                final provider = context.watch<dynamic>();
                final List<dynamic> items =
                    (provider.filteredItems as List<dynamic>?) ?? [];

                // Show the friendly placeholder if there are no todos to display.
                if (items.isEmpty) {
                  return ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(24.0),
                        child: Center(
                          child: Text(
                            'No todos yet. Your list will appear here.',
                            style: TextStyle(fontSize: 16, color: Colors.grey),
                          ),
                        ),
                      ),
                    ],
                  );
                }

                // Otherwise, display the list of filtered todos.
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final todo = items[index];
                    return ListTile(
                      title: Text(todo.toString()),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openAddTodoDialog(context),
        tooltip: 'Add Todo',
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Row with three filter buttons: All / Active / Completed.
///
/// Each button notifies the attached provider that the desired filter has
/// changed by calling `provider.setFilter(...)`.
class _FilterSelectorRow extends StatelessWidget {
  const _FilterSelectorRow({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // The exact provider type is not specified here – using `dynamic` allows the
    // call to `setFilter` without introducing an explicit dependency.
    final provider = context.read<dynamic>();

    Widget buildButton(String label) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0),
        child: OutlinedButton(
          onPressed: () => provider.setFilter(label.toLowerCase()),
          child: Text(label),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          buildButton('All'),
          buildButton('Active'),
          buildButton('Completed'),
        ],
      ),
    );
  }
}
