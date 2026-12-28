import 'dart:async';

import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/pick_chip.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/doses/data/dose_answers.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/medications/data/medication_lifecycle_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/medications/presentation/medicine_name_sheet.dart';
import 'package:familymed/features/medications/presentation/stock_part.dart';
import 'package:familymed/features/schedules/data/plan_saver.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/schedules/presentation/plan_editor.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Everything about one medicine: today's answers, its times, and stopping it.
Future<void> showMedicineSheet(
  BuildContext context, {
  required String memberId,
  required String medicationId,
}) => showFamilyMedSheet<void>(
  context,
  builder: (_) =>
      _MedicineSheet(memberId: memberId, medicationId: medicationId),
);

class _MedicineSheet extends ConsumerStatefulWidget {
  const _MedicineSheet({required this.memberId, required this.medicationId});

  final String memberId;
  final String medicationId;

  @override
  ConsumerState<_MedicineSheet> createState() => _MedicineSheetState();
}

class _MedicineSheetState extends ConsumerState<_MedicineSheet> {
  MemberMedication? _saved;
  MedicinePlan? _plan;
  String _timezone = 'Asia/Dhaka';
  bool _changed = false;
  bool _working = false;
  bool _loadFailed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final medication = await ref
          .read(medicationRepositoryProvider)
          .getMedication(widget.medicationId);
      final schedule = await ref
          .read(scheduleRepositoryProvider)
          .getCurrentSchedule(widget.medicationId);
      final member = await ref
          .read(familyRepositoryProvider)
          .getMember(widget.memberId);
      if (!mounted) return;
      setState(() {
        _saved = medication;
        _plan = MedicinePlan.fromSaved(medication, schedule);
        _timezone = member.timezone;
        _loadFailed = false;
      });
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _change(MedicinePlan plan) => setState(() {
    _plan = plan;
    _changed = true;
    _error = null;
  });

  Future<void> _rename() async {
    final plan = _plan!;
    final picked = await pickMedicineName(context, initial: plan.fullName);
    if (picked == null || !mounted) return;
    _change(
      plan.renamed(picked.name, strength: picked.strength, form: picked.form),
    );
  }

  /// Runs one change. On success the sheet closes and everything is reread.
  Future<void> _run(Future<void> Function() change) async {
    if (_working) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final saver = ref.read(planSaverProvider);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await change();
    } on Object {
      if (mounted) {
        setState(() {
          _working = false;
          _error = l10n.networkError;
        });
      }
      return;
    }
    unawaited(saver.refresh(widget.memberId));
    if (!mounted) return;
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.savedNotice)));
  }

  Future<void> _done() async {
    final l10n = AppLocalizations.of(context);
    final plan = _plan!;
    if (!_changed) {
      Navigator.of(context).pop();
      return;
    }
    if (plan.times.isEmpty || !plan.repeat.isComplete) {
      setState(
        () => _error = plan.times.isEmpty
            ? l10n.pickOneTime
            : l10n.chooseDaysError,
      );
      return;
    }
    await _run(
      () =>
          ref.read(planSaverProvider).save(_saved!, plan, timezone: _timezone),
    );
  }

  Future<void> _stop() async {
    final l10n = AppLocalizations.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.endMedicineTitle),
        content: Text(l10n.endMedicineBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirmStop'),
            style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.endMedicine),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(
      () => ref
          .read(medicationLifecycleRepositoryProvider)
          .end(widget.medicationId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final plan = _plan;
    final group = ref
        .watch(todayProvider)
        .valueOrNull
        ?.groups
        .where((group) => group.memberId == widget.memberId)
        .firstOrNull;
    final day = group == null
        ? null
        : PersonDay(
            group,
            now: DateTime.now(),
            answers: ref.watch(doseAnswersProvider),
          );
    final doses =
        day?.doses
            .where((dose) => dose.memberMedicationId == widget.medicationId)
            .toList() ??
        const <DoseProjection>[];
    final status = _saved?.status;
    final mayChange = ref.watch(canChangeProvider(widget.memberId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          plan?.fullName ??
              (doses.isEmpty ? '' : doseMedicineName(doses.first)),
          key: const Key('medicineSheetTitle'),
          style: text.titleLarge,
        ),
        const SizedBox(height: 10),
        for (final dose in doses)
          if (day!.momentOf(dose) != DoseMoment.later)
            _TodayAnswer(
              dose: dose,
              moment: day.momentOf(dose),
              mayChange: mayChange,
            ),
        if (plan == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: _loadFailed
                  ? Column(
                      children: [
                        Text(l10n.networkError),
                        TextButton(onPressed: _load, child: Text(l10n.retry)),
                      ],
                    )
                  : const CircularProgressIndicator(),
            ),
          )
        else if (status == 'ended' || status == 'completed')
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              status == 'ended' ? l10n.endedStatus : l10n.completedStatus,
              style: text.bodyMedium,
            ),
          )
        else if (!mayChange) ...[
          for (final time in plan.times)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                [
                  formatShortTime(context, time.localTime),
                  doseAmount(time.quantity, time.unit, l10n.localeName),
                  ?mealLabel(l10n, plan.meal),
                ].join(', '),
                style: text.bodyLarge,
              ),
            ),
          if (_saved?.stock case final stock?) StockText(stock),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('medicineDone'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.doneLabel),
          ),
        ] else ...[
          if (doses.isNotEmpty) const SizedBox(height: 8),
          PlanEditor(plan: plan, onChanged: _working ? (_) {} : _change),
          if ((status == 'active' || status == 'paused') &&
              plan.sharedUnit != null)
            StockPart(
              medicine: _saved!,
              unit: plan.sharedUnit!,
              onSaved: (saved) => setState(() => _saved = saved),
            ),
          ButtonPair(
            FilledButton(
              key: const Key('renameMedicine'),
              style: FilledButton.styleFrom(
                backgroundColor: FamilyMedColors.primarySoft,
                foregroundColor: FamilyMedColors.textPrimary,
              ),
              onPressed: _working ? null : _rename,
              child: Text(l10n.fixName, textAlign: TextAlign.center),
            ),
            FilledButton(
              key: const Key('stopMedicine'),
              style: FilledButton.styleFrom(
                backgroundColor: FamilyMedColors.warningSoft,
                foregroundColor: FamilyMedColors.warning,
              ),
              onPressed: _working ? null : _stop,
              child: Text(l10n.doctorStopped, textAlign: TextAlign.center),
            ),
          ),
          if (status == 'active' || status == 'paused')
            TextButton(
              key: const Key('pauseMedicine'),
              onPressed: _working
                  ? null
                  : () => _run(() async {
                      final lifecycle = ref.read(
                        medicationLifecycleRepositoryProvider,
                      );
                      status == 'active'
                          ? await lifecycle.pause(widget.medicationId)
                          : await lifecycle.resume(widget.medicationId);
                    }),
              child: Text(
                status == 'active' ? l10n.pauseShort : l10n.resumeShort,
              ),
            )
          else
            const SizedBox(height: 10),
          if (_error != null) ...[
            Text(
              _error!,
              key: const Key('medicineError'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton(
            key: const Key('medicineDone'),
            onPressed: _working ? null : _done,
            child: _working
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : Text(_changed ? l10n.saveLabel : l10n.doneLabel),
          ),
        ],
      ],
    );
  }
}

/// "Today, 8 AM   [Taken] [Not taken]". Saved at the tap, changeable any time.
class _TodayAnswer extends ConsumerWidget {
  const _TodayAnswer({
    required this.dose,
    required this.moment,
    required this.mayChange,
  });

  final DoseProjection dose;
  final DoseMoment moment;
  final bool mayChange;

  Future<void> _answer(
    BuildContext context,
    WidgetRef ref, {
    required bool taken,
  }) async {
    if (moment == (taken ? DoseMoment.taken : DoseMoment.missed)) return;
    final answers = ref.read(doseAnswersProvider.notifier);
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final given = moment == DoseMoment.taken || moment == DoseMoment.missed;
    final saved = given
        ? await answers.change(dose, taken: taken)
        : taken
        ? await answers.taken([
            dose,
          ], atScheduledTime: moment == DoseMoment.late)
        : await answers.notTaken(dose);
    if (!saved) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.networkError)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text(
            l10n.todayAt(formatShortTime(context, dose.scheduledLocalTime)),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          PickChips(
            children: [
              PickChip(
                key: Key('taken-${dose.id}'),
                label: l10n.takenButton,
                selected: moment == DoseMoment.taken,
                onTap: mayChange
                    ? () => _answer(context, ref, taken: true)
                    : null,
              ),
              PickChip(
                key: Key('missed-${dose.id}'),
                label: l10n.missedShort,
                selected: moment == DoseMoment.missed,
                onTap: mayChange
                    ? () => _answer(context, ref, taken: false)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
