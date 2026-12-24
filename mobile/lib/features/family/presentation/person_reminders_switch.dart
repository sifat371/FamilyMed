import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/schedules/data/notification_preference_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _preferenceProvider = FutureProvider.autoDispose
    .family<NotificationPreference, String>(
      (ref, memberId) => ref
          .watch(notificationPreferenceRepositoryProvider)
          .getPreference(memberId),
    );

/// Reminders for one person on this phone. Saved at the tap.
class PersonRemindersSwitch extends ConsumerStatefulWidget {
  const PersonRemindersSwitch({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<PersonRemindersSwitch> createState() =>
      _PersonRemindersSwitchState();
}

class _PersonRemindersSwitchState extends ConsumerState<PersonRemindersSwitch> {
  /// What was just chosen, while it is saved.
  bool? _chosen;

  Future<void> _set(bool enabled) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final reminders = ref.read(reminderCoordinatorProvider);
    setState(() => _chosen = enabled);
    try {
      await ref
          .read(notificationPreferenceRepositoryProvider)
          .updatePreference(widget.memberId, enabled: enabled);
      if (mounted) {
        ref.invalidate(_preferenceProvider(widget.memberId));
        await ref.read(_preferenceProvider(widget.memberId).future);
      }
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l10n.networkError)));
    }
    if (mounted) setState(() => _chosen = null);
    try {
      await reminders.refresh();
    } on Object {
      // Set again the next time the app opens.
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(_preferenceProvider(widget.memberId)).valueOrNull;
    if (saved == null) return const SizedBox.shrink();
    return SwitchListTile(
      key: const Key('personReminders'),
      contentPadding: EdgeInsets.zero,
      title: Text(AppLocalizations.of(context).remindersForPerson),
      value: _chosen ?? saved.enabled,
      onChanged: _chosen == null ? _set : null,
    );
  }
}
