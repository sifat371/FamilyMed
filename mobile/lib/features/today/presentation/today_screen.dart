import 'dart:async';

import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/notifications/reminder_plan.dart'
    show notificationSnooze;
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/core/widgets/green_head.dart';
import 'package:familymed/core/widgets/foil_strip.dart';
import 'package:familymed/features/account/presentation/account_sheet.dart';
import 'package:familymed/features/doses/data/dose_answers.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/presentation/stock_part.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/presentation/day_pockets.dart';
import 'package:familymed/features/today/presentation/simple_home.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The home screen. It asks for one thing at a time, then shows the family.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key, this.focusDoseId});

  /// The dose of a tapped reminder. Its person comes first.
  final String? focusDoseId;

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  Timer? _refreshTimer;
  Timer? _readingTimer;
  final _scroll = ScrollController();

  /// Shown once after "No": what to do about a dose nobody took.
  bool _showLateNote = false;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      ref
        ..invalidate(todayProvider)
        ..invalidate(runningLowProvider)
        ..invalidate(waitingPrescriptionsProvider);
    });
    // A photo takes about a minute to read, so look more often meanwhile.
    _readingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final waiting = ref.read(waitingPrescriptionsProvider).valueOrNull;
      if (waiting?.any((item) => !item.ready) ?? false) {
        ref.invalidate(waitingPrescriptionsProvider);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _readingTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _answer(
    Future<bool> Function(DoseAnswers answers) save,
    String notice, {
    List<DoseProjection> undo = const [],
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final answers = ref.read(doseAnswersProvider.notifier);
    unawaited(HapticFeedback.mediumImpact());
    // What comes next is at the top, and may be shorter than before.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(notice),
          duration: const Duration(seconds: 5),
          persist: false,
          action: undo.isEmpty
              ? null
              : SnackBarAction(
                  label: l10n.undo,
                  onPressed: () async {
                    if (mounted) setState(() => _showLateNote = false);
                    if (await answers.undo(undo)) return;
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.undoFailed)),
                    );
                  },
                ),
        ),
      );
    if (await save(answers)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.networkError)));
  }

  void _taken(List<DoseProjection> doses) => unawaited(
    _answer(
      (answers) => answers.taken(doses),
      AppLocalizations.of(context).savedNotice,
      undo: doses,
    ),
  );

  void _snooze(List<DoseProjection> doses) {
    final time = formatShortInstant(
      context,
      DateTime.now().add(notificationSnooze),
      doses.first.timezone,
    );
    unawaited(
      _answer(
        (answers) => answers.snooze(doses),
        AppLocalizations.of(context).snoozedNotice(time),
      ),
    );
  }

  void _late(DoseProjection dose, {required bool wasTaken}) {
    setState(() => _showLateNote = !wasTaken);
    unawaited(
      _answer(
        (answers) => wasTaken
            ? answers.taken([dose], atScheduledTime: true)
            : answers.notTaken(dose),
        AppLocalizations.of(context).savedNotice,
        undo: [dose],
      ),
    );
  }

  /// "I am not taking it this time", for everything that is due.
  void _notTaken(List<DoseProjection> doses) => unawaited(
    _answer(
      (answers) async {
        var saved = true;
        for (final dose in doses) {
          saved = await answers.notTaken(dose) && saved;
        }
        return saved;
      },
      AppLocalizations.of(context).savedNotice,
      undo: doses,
    ),
  );

  Future<void> _refresh() async {
    ref
      ..invalidate(todayProvider)
      ..invalidate(runningLowProvider)
      ..invalidate(waitingPrescriptionsProvider);
    try {
      await ref.read(todayProvider.future);
    } on Object {
      // The screen shows a retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final loaded = today.valueOrNull;
    if (loaded != null && ref.watch(simpleScreenProvider)) {
      return _simple(loaded);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: 24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: today.when(
              skipLoadingOnRefresh: true,
              loading: () => [
                const _HomeHead(children: [SizedBox(height: 90)]),
                const SizedBox(height: 80),
                const Center(child: CircularProgressIndicator()),
              ],
              error: (_, _) => [
                const _HomeHead(children: [SizedBox(height: 90)]),
                const SizedBox(height: 40),
                FamilyMedLoadError(
                  onRetry: () => ref.invalidate(todayProvider),
                ),
              ],
              data: _home,
            ),
          ),
        ),
      ),
    );
  }

  HomePicture _pictureOf(TodayLoadResult result) {
    final answers = ref.watch(doseAnswersProvider);
    return HomePicture.of([
      for (final group in result.groups)
        PersonDay(group, now: DateTime.now(), answers: answers),
    ], focusDoseId: widget.focusDoseId);
  }

  Widget _simple(TodayLoadResult result) {
    final picture = _pictureOf(result);
    final answers = ref.watch(doseAnswersProvider);
    final now = DateTime.now();
    return SimpleHome(
      picture: picture,
      next: upcomingDoses(
        [
          for (final person in picture.people) ...person.later,
          ...ref.watch(savedRemindersProvider).valueOrNull ??
              const <DoseProjection>[],
        ].where((dose) => !answers.containsKey(dose.id)),
        now: now,
        limit: 1,
      ).firstOrNull,
      isOffline: result.isOffline,
      showLateNote: _showLateNote && picture.moment != HomeMoment.due,
      onTaken: _taken,
      onSnooze: _snooze,
      onNotTaken: _notTaken,
      onLate: (dose, taken) => _late(dose, wasTaken: taken),
      onLateNoteRead: () => setState(() => _showLateNote = false),
      onRefresh: _refresh,
    );
  }

  List<Widget> _home(TodayLoadResult result) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final answers = ref.watch(doseAnswersProvider);
    final picture = _pictureOf(result);
    final waiting =
        ref.watch(waitingPrescriptionsProvider).valueOrNull ?? const [];
    final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));
    final saved = ref.watch(savedRemindersProvider).valueOrNull ?? const [];
    final next = upcomingDoses(
      [
        for (final person in picture.people) ...person.later,
        ...saved,
      ].where((dose) => !answers.containsKey(dose.id)),
      now: now,
    );
    final names = {
      for (final person in picture.people)
        person.group.memberId: person.group.name,
    };
    String nameOf(DoseProjection dose) =>
        names[dose.familyMemberId] ?? dose.familyMemberName ?? '';

    final low = ref.watch(runningLowProvider).valueOrNull ?? const [];
    final hasMedicine =
        next.isNotEmpty || picture.people.any((p) => p.doses.isNotEmpty);
    final note = _showLateNote && picture.moment != HomeMoment.due;
    final quiet = hasMedicine && !note && picture.moment == HomeMoment.calm;
    // Nobody is looked after while the phone keeps reminders quiet.
    final blocked = ref.watch(remindersBlockedProvider);
    // Somebody this account may only look after from a distance.
    final unmarked = picture.people
        .where((p) => p.isUnmarkedElsewhere)
        .firstOrNull;
    final only = picture.people.length == 1 ? picture.people.single : null;
    final strip = picture.moment == HomeMoment.due ? picture.person : only;
    // Nothing to remind about yet: no warnings, only how it works.
    final brandNew = !hasMedicine && picture.people.isEmpty;

    return [
      _HomeHead(
        children: [
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 250),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topLeft,
              children: [...previous, ?current],
            ),
            child: Semantics(
              key: ValueKey((
                note,
                hasMedicine,
                picture.moment,
                blocked,
                picture.person?.group.memberId,
                picture.lateDose?.id,
              )),
              liveRegion: true,
              container: true,
              explicitChildNodes: true,
              child: !hasMedicine
                  ? (picture.people.isEmpty ||
                            picture.people.any((p) => p.group.canChange))
                        ? _FirstMedicine(
                            onAdd: () => context.push('/add'),
                            // Only for somebody who starts here.
                            onCode: picture.people.isEmpty
                                ? () => context.push('/join')
                                : null,
                          )
                        : _Moment(title: l10n.simpleEmpty)
                  : note
                  ? _LateNote(
                      onDone: () {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        setState(() => _showLateNote = false);
                      },
                    )
                  : switch (picture.moment) {
                      HomeMoment.due => _Due(
                        person: picture.person!,
                        onTaken: _taken,
                        onSnooze: _snooze,
                      ),
                      HomeMoment.late => _Late(
                        person: picture.person!,
                        dose: picture.lateDose!,
                        onAnswer: (taken) =>
                            _late(picture.lateDose!, wasTaken: taken),
                      ),
                      HomeMoment.calm when blocked => _Moment(
                        key: const Key('homeBlocked'),
                        title: l10n.remindersBlocked,
                        child: FilledButton(
                          key: const Key('turnOnReminders'),
                          style: actionButtonStyle(),
                          onPressed: () => turnOnReminders(ref),
                          child: Text(l10n.turnOn),
                        ),
                      ),
                      HomeMoment.calm when unmarked != null => _Moment(
                        key: const Key('homeUnmarked'),
                        title: '${unmarked.group.name}: ${l10n.notMarkedYet}',
                        child: unmarked.group.hasOwnPhone
                            ? Text(
                                l10n.notMarkedOnPhone(unmarked.group.name),
                                style: text.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              )
                            : null,
                      ),
                      HomeMoment.calm => _Moment(
                        key: const Key('homeCalm'),
                        title: picture.anyMissed
                            ? l10n.homeCalmMissed
                            : l10n.homeCalm,
                        child: next.isEmpty
                            ? null
                            : Text(
                                l10n.homeNext(
                                  nameOf(next.first.first),
                                  upcomingWhen(
                                    context,
                                    next.first.first,
                                    now: now,
                                  ),
                                ),
                                style: text.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    },
            ),
          ),
          if (strip != null && strip.doses.isNotEmpty) ...[
            const SizedBox(height: 16),
            FoilStrip(dayPockets(context, strip, myId: myId)),
          ],
          if (result.isOffline) ...[
            const SizedBox(height: 12),
            Text(
              l10n.offlineNotice,
              key: const Key('offlineNotice'),
              style: text.bodySmall?.copyWith(color: Colors.white),
            ),
          ],
        ],
      ),
      if (brandNew)
        const _HowItWorks()
      else if (blocked && !quiet)
        _ReminderProblem(
          key: const Key('remindersBlocked'),
          text: l10n.remindersBlocked,
          buttonKey: const Key('turnOnReminders'),
          onFix: () => turnOnReminders(ref),
        )
      else if (ref.watch(remindersLateProvider))
        _ReminderProblem(
          key: const Key('remindersLate'),
          text: l10n.remindersLate,
          buttonKey: const Key('allowOnTime'),
          onFix: () =>
              ref.read(reminderDiagnosticsProvider)?.openExactAlarmSettings(),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in waiting)
              _WaitingPhoto(
                item,
                onCheck: () async {
                  await context.push('/prescriptions/${item.id}/review');
                  if (mounted) ref.invalidate(waitingPrescriptionsProvider);
                },
              ),
            if (picture.people.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final (index, person) in picture.people.indexed) ...[
                if (index > 0) const Divider(height: 1),
                _PersonRow(person: person, myId: myId),
              ],
            ],
            if (low.isNotEmpty) BuySoonCard(low, nameOf: (id) => names[id]),
            if (next.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(l10n.comingUp, style: text.titleMedium),
              const SizedBox(height: 8),
              for (final group in next)
                _UpcomingRow(
                  when: upcomingWhen(context, group.first, now: now),
                  name: nameOf(group.first),
                  what: group.doses.length == 1
                      ? doseMedicineName(group.first)
                      : l10n.medicineCount(group.doses.length),
                ),
            ],
          ],
        ),
      ),
    ];
  }
}

class _HomeHead extends ConsumerWidget {
  const _HomeHead({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final name = ref.watch(
      authControllerProvider.select((auth) => auth.user?.name ?? ''),
    );
    return GreenHead(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  MaterialLocalizations.of(
                    context,
                  ).formatFullDate(DateTime.now()),
                  key: const Key('todayDateLine'),
                  // Built above the white text of the green, so say it here.
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.white),
                ),
              ),
              IconButton(
                key: const Key('openAccount'),
                tooltip: l10n.yourAccount,
                onPressed: () => showAccountSheet(context),
                icon: FamilyMedAvatar(name: name, size: 36),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class _Moment extends StatelessWidget {
  const _Moment({super.key, required this.title, this.child});

  final String title;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        key: const Key('homeTitle'),
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      if (child != null) ...[const SizedBox(height: 12), child!],
    ],
  );
}

class _Due extends StatelessWidget {
  const _Due({
    required this.person,
    required this.onTaken,
    required this.onSnooze,
  });

  final PersonDay person;
  final ValueChanged<List<DoseProjection>> onTaken;
  final ValueChanged<List<DoseProjection>> onSnooze;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Moment(
      title: dueTitle(context, person),
      child: Material(
        color: FamilyMedColors.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          // Dark text again: this card is white on green with white text.
          data: FamilyMedTheme.light,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final dose in person.due)
                  MedicineLine(
                    key: Key('due-${dose.id}'),
                    name: doseMedicineName(dose),
                    detail: doseInstruction(context, dose),
                    onTap: () => context.push(
                      '/family/${dose.familyMemberId}'
                      '?medicine=${dose.memberMedicationId}',
                    ),
                  ),
                const SizedBox(height: 8),
                ButtonPair(
                  FilledButton(
                    key: const Key('takeDue'),
                    style: actionButtonStyle(),
                    onPressed: () => onTaken(person.due),
                    child: Text(
                      person.due.length == 1
                          ? l10n.takenButton
                          : l10n.allTakenButton,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton(
                    key: const Key('snoozeDue'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FamilyMedColors.primarySoft,
                      foregroundColor: FamilyMedColors.textPrimary,
                    ),
                    onPressed: () => onSnooze(person.due),
                    child: Text(l10n.snoozeShort, textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Late extends StatelessWidget {
  const _Late({
    required this.person,
    required this.dose,
    required this.onAnswer,
  });

  final PersonDay person;
  final DoseProjection dose;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Moment(
      title: lateQuestion(context, person, dose),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (person.group.hasOwnPhone) ...[
            Text(
              l10n.notMarkedOnPhone(person.group.name),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 12),
          ],
          ButtonPair(
            FilledButton(
              key: const Key('lateYes'),
              style: whiteButtonStyle(),
              onPressed: () => onAnswer(true),
              child: Text(l10n.yes),
            ),
            FilledButton(
              key: const Key('lateNo'),
              style: whiteButtonStyle(),
              onPressed: () => onAnswer(false),
              child: Text(l10n.no),
            ),
          ),
        ],
      ),
    );
  }
}

class _LateNote extends StatelessWidget {
  const _LateNote({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Moment(
      key: const Key('lateNote'),
      title: l10n.lateNoteTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.lateNoteBody,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('lateNoteOk'),
            style: whiteButtonStyle(),
            onPressed: onDone,
            child: Text(l10n.okLabel),
          ),
        ],
      ),
    );
  }
}

class _FirstMedicine extends StatelessWidget {
  const _FirstMedicine({required this.onAdd, this.onCode});

  final VoidCallback onAdd;
  final VoidCallback? onCode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Moment(
      key: const Key('homeEmpty'),
      title: l10n.homeEmptyTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.homeEmptyBody,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('addFirstMedicine'),
            style: actionButtonStyle(),
            onPressed: onAdd,
            child: Text(l10n.addMedicine),
          ),
          if (onCode != null) ...[
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('haveCode'),
              style: quietButtonStyle(),
              onPressed: onCode,
              child: Text(l10n.haveCode, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}

/// The whole app in three lines, until the first medicine is there.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      key: const Key('howItWorks'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        children: [
          for (final (icon, line) in [
            (Icons.photo_camera_outlined, l10n.howAdd),
            (Icons.fact_check_outlined, l10n.howCheck),
            (Icons.notifications_active_outlined, l10n.howRemind),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(icon, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      line,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One line for something only this phone's settings can put right.
class _ReminderProblem extends StatelessWidget {
  const _ReminderProblem({
    super.key,
    required this.text,
    required this.buttonKey,
    required this.onFix,
  });

  final String text;
  final Key buttonKey;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: FamilyMedColors.warningSoft,
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text(text)),
          TextButton(
            key: buttonKey,
            onPressed: onFix,
            child: Text(AppLocalizations.of(context).turnOn),
          ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person, required this.myId});

  final PersonDay person;
  final String? myId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final group = person.group;
    final status = person.due.isNotEmpty
        ? l10n.dueNow
        : person.late_.isNotEmpty
        ? l10n.notMarkedYet
        : person.later.isNotEmpty
        ? l10n.rowNext(
            formatShortInstant(
              context,
              person.later.first.effectiveReminderAt,
              group.timezone,
            ),
          )
        : person.doses.isNotEmpty
        ? l10n.rowDone
        : l10n.rowNothing;
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: Key('person-${group.memberId}'),
        onTap: () => context.push('/family/${group.memberId}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                FamilyMedAvatar(name: group.name, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        status,
                        style: person.late_.isEmpty
                            ? text.bodySmall
                            : text.bodySmall?.copyWith(
                                color: FamilyMedColors.warning,
                                fontWeight: FontWeight.w600,
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MiniStrip(
                  dayPockets(context, person, myId: myId),
                  label: l10n.dosesTakenToday(
                    person.taken.length,
                    person.doses.length,
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: FamilyMedColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A photo that waits for somebody, so that leaving the page loses nothing.
class _WaitingPhoto extends StatelessWidget {
  const _WaitingPhoto(this.item, {required this.onCheck});

  final WaitingPrescription item;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Material(
        color: item.ready
            ? FamilyMedColors.warningSoft
            : FamilyMedColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('waiting-${item.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: item.ready ? onCheck : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  item.ready
                      ? Icons.fact_check_outlined
                      : Icons.hourglass_top_rounded,
                  color: FamilyMedColors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.ready
                        ? l10n.rxReady(item.memberName)
                        : l10n.rxReading(item.memberName),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                if (item.ready) const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({
    required this.when,
    required this.name,
    required this.what,
  });

  final String when;
  final String name;
  final String what;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          style: text.bodyMedium,
          children: [
            TextSpan(
              text: '$when  ',
              style: const TextStyle(color: FamilyMedColors.textSecondary),
            ),
            TextSpan(
              text: '$name ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: what),
          ],
        ),
      ),
    );
  }
}
