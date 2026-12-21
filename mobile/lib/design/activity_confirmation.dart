import 'package:flutter/material.dart';

import 'customer_activity.dart';

Future<bool> confirmActivity(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String description,
  required String confirm,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(dialog, false),
                icon: const Icon(Icons.close),
              ),
            ),
            Icon(icon, size: 38, color: Theme.of(dialog).colorScheme.error),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center),
          ],
        ),
        content: Text(description, textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(dialog).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(confirm),
          ),
          FilledButton(
            style: activityButtonStyle,
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(cancel),
          ),
        ],
      ),
    ) ??
    false;
