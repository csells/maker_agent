import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// A single to-do item widget displaying a checkbox, the to-do title and a
/// delete (trash) icon button.
///
/// The visual layout is:
///   [ Checkbox ]  Title text (expands)                [ delete icon ]
///
/// * `id` – Unique identifier of the todo used by the provider to toggle
///   completion state.
/// * `title` – The description of the task to be shown.
/// * `isCompleted` – Whether the task is marked as completed; controls both
///   the checkbox state and (optionally) a line-through decoration for the
///   text.
/// * `onDelete` – Optional callback fired after the todo is removed via the
///   provider.
class TodoItem extends StatelessWidget {
  const TodoItem({
    Key? key,
    required this.id,
    required this.title,
    required this.isCompleted,
    this.onDelete,
  }) : super(key: key);

  final String id;
  final String title;
  final bool isCompleted;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Checkbox(
          value: isCompleted,
          onChanged: (_) {
            // Notify the provider to toggle the completion state of this todo.
            // Using `dynamic` keeps us agnostic of the exact provider type while
            // still enabling the required call.
            Provider.of<dynamic>(context, listen: false).toggle(id);
          },
        ),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              decoration: isCompleted ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: () {
            // Remove the todo via the provider and optionally notify a listener.
            Provider.of<dynamic>(context, listen: false).delete(id);
            if (onDelete != null) {
              onDelete!();
            }
          },
        ),
      ],
    );
  }
}
