import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'theme.dart';

/// "A new version is available": true to update now, false to be reminded later.
Future<bool?> showUpdateDialog(BuildContext context) => showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        icon: Icon(Icons.system_update_rounded, size: 40, color: d.c.accent),
        title: Text(d.t('update.title'), textAlign: TextAlign.center),
        content: Text(d.t('update.body'), textAlign: TextAlign.center),
        // Stacked: two long labels don't fit side by side on a phone.
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(d.t('update.now'))),
              const SizedBox(height: 4),
              TextButton(onPressed: () => Navigator.pop(d, false), child: Text(d.t('update.later'))),
            ],
          ),
        ],
      ),
    );
