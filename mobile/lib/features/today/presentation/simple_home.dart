import 'dart:async';

import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/phone/phone_actions.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/foil_strip.dart';
import 'package:familymed/core/widgets/green_head.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/account/presentation/account_sheet.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/presentation/day_pockets.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// For the person who takes the medicine: what to take now, one very large
/// answer, and nothing to get lost in.
class SimpleHome extends ConsumerWidget {
  const SimpleHome({
    super.key,
    required this.picture,
    required this.next,
    required this.isOffline,
    required this.showLateNote,
    required this.onTaken,
    required this.onSnooze,
    required this.onNotTaken,
    required this.onLate,
    required this.onLateNoteRead,
    required this.onRefresh,
  });

  final HomePicture picture;
  final UpcomingDoses? next;
  final bool isOffline;
  final bool showLateNote;
  final ValueChanged<List<DoseProjection>> onTaken;
  final ValueChanged<List<DoseProjection>> onSnooze;
  final ValueChanged<List<DoseProjection>> onNotTaken;
  final void Function(DoseProjection dose, bool taken) onLate;
  final VoidCallback onLateNoteRead;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authControllerProvider).user;
    final person = picture.person ?? picture.people.firstOrNull;
    final due = !showLateNote && picture.moment == HomeMoment.due;
    final late_ = !showLateNote && picture.moment == HomeMoment.late;
    final blocked = ref.watch(remindersBlockedProvider);
    final empty = next == null && picture.people.every((p) => p.doses.isEmpty);

    final (title, body) = showLateNote
        ? (l10n.lateNoteTitle, l10n.lateNoteBody)
        : due
        ? (dueTitle(context, person!), null)
        : late_
        ? (lateQuestion(context, person!, picture.lateDose!), null)
        : empty
        ? (l10n.simpleEmpty, l10n.simpleEmptyBody)
        : (
            l10n.simpleCalm,
            [
              if (next case final next?)
                l10n.simpleNext(
                  upcomingWhen(context, next.first, now: DateTime.now()),
                ),
              // Promise it only when the phone may really ring.
              if (next != null && !blocked) l10n.simpleWillRing,
            ].join('\n'),
          );

    return OnGreen(
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          return Scaffold(
            key: const Key('simpleHome'),
            backgroundColor: FamilyMedColors.primary,
            body: SafeArea(
              child: RefreshIndicator(
                onRefresh: onRefresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatFullDate(DateTime.now()),
                            style: text.bodyLarge,
                          ),
                        ),
                        IconButton(
                          key: const Key('openAccount'),
                          tooltip: l10n.yourAccount,
                          onPressed: () => showAccountSheet(context),
                          icon: FamilyMedAvatar(
                            name: user?.name ?? '',
                            size: 36,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      header: true,
                      child: Text(
                        title,
                        key: const Key('homeTitle'),
                        style: text.headlineLarge,
                      ),
                    ),
                    if (body != null && body.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(body, style: text.titleLarge),
                    ],
                    if (due) ...[
                      const SizedBox(height: 16),
                      _Medicines(person!.due),
                    ],
                    if (blocked && !empty) ...[
                      const SizedBox(height: 16),
                      Text(l10n.remindersBlocked, style: text.titleMedium),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const Key('turnOnReminders'),
                        style: whiteButtonStyle(),
                        onPressed: () => turnOnReminders(ref),
                        child: Text(l10n.turnOn),
                      ),
                    ],
                    if (person != null && person.doses.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      FoilStrip(dayPockets(context, person, myId: user?.id)),
                    ],
                    if (isOffline) ...[
                      const SizedBox(height: 14),
                      Text(
                        l10n.offlineNotice,
                        key: const Key('offlineNotice'),
                        style: text.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            bottomNavigationBar: !(due || late_ || showLateNote)
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: showLateNote
                            ? [
                                _Big(
                                  key: const Key('lateNoteOk'),
                                  label: l10n.okLabel,
                                  onPressed: onLateNoteRead,
                                ),
                              ]
                            : late_
                            ? [
                                ButtonPair(
                                  _Big(
                                    key: const Key('lateYes'),
                                    label: l10n.yes,
                                    plain: true,
                                    onPressed: () =>
                                        onLate(picture.lateDose!, true),
                                  ),
                                  _Big(
                                    key: const Key('lateNo'),
                                    label: l10n.no,
                                    plain: true,
                                    onPressed: () =>
                                        onLate(picture.lateDose!, false),
                                  ),
                                ),
                              ]
                            : [
                                _Big(
                                  key: const Key('takeDue'),
                                  label: person!.due.length == 1
                                      ? l10n.iTookIt
                                      : l10n.iTookThem,
                                  icon: Icons.check_rounded,
                                  onPressed: () => onTaken(person.due),
                                ),
                                const SizedBox(height: 10),
                                _More(
                                  person: person,
                                  onNotNow: () => _notNow(context, person.due),
                                ),
                              ],
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  void _notNow(BuildContext context, List<DoseProjection> doses) => unawaited(
    showFamilyMedSheet<void>(
      context,
      builder: (sheet) {
        final l10n = AppLocalizations.of(sheet);
        void choose(ValueChanged<List<DoseProjection>> action) {
          Navigator.of(sheet).pop();
          action(doses);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(
              l10n.notNowTitle,
              style: Theme.of(sheet).textTheme.headlineSmall,
            ),
            FilledButton(
              key: const Key('snoozeDue'),
              onPressed: () => choose(onSnooze),
              child: Text(l10n.remind15, textAlign: TextAlign.center),
            ),
            OutlinedButton(
              key: const Key('willNotTake'),
              onPressed: () => choose(onNotTaken),
              child: Text(l10n.willNotTake, textAlign: TextAlign.center),
            ),
          ],
        );
      },
    ),
  );
}

/// One size larger than anywhere else.
class _Medicines extends StatelessWidget {
  const _Medicines(this.doses);

  final List<DoseProjection> doses;

  @override
  Widget build(BuildContext context) {
    final base = FamilyMedTheme.light;
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.copyWith(
          bodyLarge: base.textTheme.headlineSmall,
          bodySmall: base.textTheme.bodyLarge?.copyWith(fontSize: 19),
        ),
      ),
      child: Material(
        color: FamilyMedColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final (index, dose) in doses.indexed) ...[
                if (index > 0) const Divider(height: 1),
                MedicineLine(
                  key: Key('due-${dose.id}'),
                  name: doseMedicineName(dose),
                  detail: doseInstruction(context, dose),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.plain = false,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  /// Yes and no weigh the same.
  final bool plain;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: (plain ? whiteButtonStyle() : actionButtonStyle()).copyWith(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(76)),
      textStyle: WidgetStatePropertyAll(
        FamilyMedTheme.light.textTheme.headlineMedium,
      ),
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 10,
      children: [
        if (icon != null) Icon(icon, size: 34),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    ),
  );
}

/// "Read aloud", where the phone has a voice for this language, and "Not now".
class _More extends ConsumerStatefulWidget {
  const _More({required this.person, required this.onNotNow});

  final PersonDay person;
  final VoidCallback onNotNow;

  @override
  ConsumerState<_More> createState() => _MoreState();
}

class _MoreState extends ConsumerState<_More> {
  late final PhoneActions _phone;

  @override
  void initState() {
    super.initState();
    // Kept, because `ref` is gone by the time this is disposed.
    _phone = ref.read(phoneActionsProvider);
  }

  @override
  void dispose() {
    unawaited(_phone.stopSpeaking());
    super.dispose();
  }

  void _speak(String language) => unawaited(
    _phone.speak(
      [
        dueTitle(context, widget.person),
        for (final dose in widget.person.due)
          '${doseMedicineName(dose)}, ${doseInstruction(context, dose)}',
      ].join('. '),
      language,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final notNow = FilledButton(
      key: const Key('notNow'),
      style: quietButtonStyle(),
      onPressed: widget.onNotNow,
      child: Text(l10n.notNow, textAlign: TextAlign.center),
    );
    if (!(ref.watch(canSpeakProvider(language)).valueOrNull ?? false)) {
      return notNow;
    }
    return ButtonPair(
      FilledButton.icon(
        key: const Key('readAloud'),
        style: quietButtonStyle(),
        onPressed: () => _speak(language),
        icon: const Icon(Icons.volume_up_rounded),
        label: Text(l10n.readAloud, textAlign: TextAlign.center),
      ),
      notNow,
    );
  }
}
