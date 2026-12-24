import 'package:familymed/core/notifications/reminder_check_card.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Opened only by somebody whose reminders do not ring.
class ReminderHelpScreen extends StatelessWidget {
  const ReminderHelpScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(AppLocalizations.of(context).remindersNotRinging),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: const [ReminderCheckCard()],
      ),
    ),
  );
}
