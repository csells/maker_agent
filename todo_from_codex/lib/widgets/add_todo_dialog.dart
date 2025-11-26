import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// A reusable dialog that lets the user enter a todo title and either cancel
/// or confirm the addition.
///
/// Once the user hits the “Add” button (or submits the text-field) the widget
/// looks up a provider that exposes an `add(String)` method and passes the
/// title to it. On success the dialog is automatically closed via
/// `Navigator.pop`.
class AddTodoDialog extends StatefulWidget {
  /// Optional callback that is still invoked after the provider has been
  /// updated (mainly for legacy/tests).
  final void Function(String title)? onAdd;

  const AddTodoDialog({Key? key, this.onAdd}) : super(key: key);

  @override
  State<AddTodoDialog> createState() => _AddTodoDialogState();
}

class _AddTodoDialogState extends State<AddTodoDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleAdd() {
    final title = _controller.text.trim();
    if (title.isEmpty) return; // Do nothing if the text is blank.

    // Try to obtain a provider up the tree that exposes an `add(String)` API.
    // The exact concrete type is irrelevant here, so we fetch `dynamic`.
    final dynamic provider = Provider.of<dynamic>(context, listen: false);
    try {
      provider.add(title);
    } catch (_) {
      // If the provider is missing or does not have an `add` method we fall
      // back to the (deprecated) external callback so existing code keeps
      // working.
      widget.onAdd?.call(title);
    }

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Todo'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          labelText: 'Todo title',
          border: OutlineInputBorder(),
        ),
        autofocus: true,
        onSubmitted: (_) => _handleAdd(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _handleAdd,
          child: const Text('Add'),
        ),
      ],
    );
  }
}