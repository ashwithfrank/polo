import 'package:flutter/material.dart';

/// Asks before a running job is thrown away. True when the person wants to stop.
Future<bool> confirmStop(BuildContext context) async {
  final stop = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Stop this job?'),
      content: const Text("The work done so far will be lost and nothing will be saved."),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep going'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Stop'),
        ),
      ],
    ),
  );
  return stop ?? false;
}
