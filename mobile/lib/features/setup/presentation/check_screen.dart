import 'dart:async';

import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/medications/presentation/medicine_name_sheet.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_photo.dart';
import 'package:familymed/features/schedules/presentation/plan_text.dart';
import 'package:familymed/features/setup/data/setup_controller.dart';
import 'package:familymed/features/setup/domain/setup_line.dart';
import 'package:familymed/features/setup/presentation/setup_line_sheet.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// "Is this right?" Everything that was read, on one list, with one button.
/// What could not be read for certain is asked in place.
class CheckScreen extends ConsumerStatefulWidget {
  const CheckScreen({super.key, this.prescriptionId});

  /// Set when an unfinished prescription is opened again.
  final String? prescriptionId;

  @override
  ConsumerState<CheckScreen> createState() => _CheckScreenState();
}

class _CheckScreenState extends ConsumerState<CheckScreen> {
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _loading = widget.prescriptionId != null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    final id = widget.prescriptionId;
    if (id == null) {
      final setup = ref.read(setupProvider);
      if (setup.person == null) {
        // The app was closed meanwhile; there is nothing to check.
        context.go('/today');
        return;
      }
      // A typed medicine has one question. Ask it at once.
      if (setup.prescriptionId == null &&
          setup.lines.length == 1 &&
          setup.questionAt(0) == SetupQuestion.times) {
        await showSetupLineSheet(context, setup.lines.first.creationId);
      }
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      await ref.read(setupProvider.notifier).resume(id);
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _addTyped() async {
    final picked = await pickMedicineName(context);
    if (picked == null || !mounted) return;
    final setup = ref.read(setupProvider.notifier);
    if (!await setup.addTyped(
      picked.name,
      strength: picked.strength,
      form: picked.form,
    )) {
      return;
    }
    if (!mounted) return;
    final state = ref.read(setupProvider);
    if (state.questionAt(state.lines.length - 1) == SetupQuestion.times) {
      await showSetupLineSheet(context, state.lines.last.creationId);
    }
  }

  Future<void> _start() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await ref.read(setupProvider.notifier).start()) return;
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(l10n.remindersStarted)));
    context.go('/today');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final setup = ref.watch(setupProvider);
    final name = setup.person?.member?.name ?? setup.person?.name ?? '';
    final prescriptionId = setup.prescriptionId;
    final open = setup.openQuestions;

    return PopScope(
      canPop: !setup.saving,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.checkTitle)),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _failed
              ? FamilyMedLoadError(onRetry: _open)
              : Column(
                  children: [
                    Expanded(
                      child: AbsorbPointer(
                        absorbing: setup.saving,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [
                            Row(
                              children: [
                                FamilyMedAvatar(name: name, size: 36),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    l10n.checkFor(name),
                                    style: text.titleMedium,
                                  ),
                                ),
                                if (prescriptionId != null)
                                  TextButton(
                                    key: const Key('seePhoto'),
                                    onPressed: () => showPrescriptionPhoto(
                                      context,
                                      prescriptionId,
                                    ),
                                    child: Text(l10n.seePhoto),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            for (final (index, line)
                                in setup.lines.indexed) ...[
                              if (index > 0) const Divider(height: 1),
                              _Line(
                                line: line,
                                question: setup.questionAt(index),
                              ),
                            ],
                            if (setup.lines.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Text(
                                  l10n.nothingToStart,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            const SizedBox(height: 12),
                            if (prescriptionId != null)
                              Text(l10n.comparePaper, style: text.bodySmall),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                key: const Key('addMissing'),
                                onPressed: _addTyped,
                                icon: const Icon(Icons.add_rounded, size: 20),
                                label: Text(l10n.addMissing),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _Footer(
                      note: setup.saveFailed
                          ? l10n.setupInterrupted
                          : open > 0
                          ? l10n.answerFirst(open)
                          : null,
                      isError: setup.saveFailed,
                      busy: setup.saving,
                      onStart: setup.canStart ? _start : null,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.note,
    required this.isError,
    required this.busy,
    required this.onStart,
  });

  final String? note;
  final bool isError;
  final bool busy;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: FamilyMedColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Semantics(
                liveRegion: isError,
                child: Text(
                  note!,
                  key: const Key('checkNote'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isError ? FamilyMedColors.warning : null,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              key: const Key('startReminders'),
              onPressed: onStart,
              child: busy
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Text(l10n.startReminders),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends ConsumerWidget {
  const _Line({required this.line, required this.question});

  final SetupLine line;
  final SetupQuestion? question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = line.plan;
    return Column(
      key: Key('line-${line.extraction?.id ?? line.creationId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // An unread name is only shown as what it is: a question.
        if (question != SetupQuestion.name)
          MedicineLine(
            name: plan.fullName,
            detail: planSummary(context, plan),
            onTap: () => showSetupLineSheet(context, line.creationId),
          ),
        if (question != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _Question(line: line, question: question!),
          ),
      ],
    );
  }
}

class _Question extends ConsumerWidget {
  const _Question({required this.line, required this.question});

  final SetupLine line;
  final SetupQuestion question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final setup = ref.read(setupProvider.notifier);
    final id = line.creationId;
    final name = line.plan.fullName;
    final written = question == SetupQuestion.name
        ? line.extraction?.rawText
        : line.plan.rawInstruction;

    final white = FilledButton.styleFrom(
      backgroundColor: FamilyMedColors.surface,
      foregroundColor: FamilyMedColors.textPrimary,
    );
    Widget choice(Key key, String label, VoidCallback onPressed) =>
        FilledButton(
          key: key,
          style: white,
          onPressed: onPressed,
          child: Text(label, textAlign: TextAlign.center),
        );
    Widget leaveOut(String label) => TextButton(
      key: Key('leaveOut-$id'),
      onPressed: () => setup.remove(id),
      child: Text(label),
    );

    return Container(
      key: Key('question-${question.name}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FamilyMedColors.warningSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(switch (question) {
            SetupQuestion.name => l10n.askName,
            SetupQuestion.duplicate => l10n.askDuplicate(name),
            SetupQuestion.days => l10n.askDays(name),
            SetupQuestion.times => l10n.askTimes(name),
          }, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          if (written != null && written.isNotEmpty)
            Text(l10n.writtenAs(written), style: text.bodyMedium),
          ...switch (question) {
            SetupQuestion.name => [
              for (final option in _names())
                choice(Key('name-${option.label}'), option.label, () {
                  setup.setName(
                    id,
                    option.name,
                    strength: option.strength,
                    form: option.form,
                    candidateId: option.candidateId,
                  );
                }),
              ButtonPair(
                TextButton(
                  key: Key('otherName-$id'),
                  onPressed: () async {
                    final picked = await pickMedicineName(
                      context,
                      initial: line.plan.name,
                    );
                    if (picked == null) return;
                    setup.setName(
                      id,
                      picked.name,
                      strength: picked.strength,
                      form: picked.form,
                    );
                  },
                  child: Text(l10n.somethingElse, textAlign: TextAlign.center),
                ),
                leaveOut(l10n.notAMedicine),
              ),
            ],
            SetupQuestion.duplicate => [
              ButtonPair(
                choice(
                  Key('same-$id'),
                  l10n.duplicateSame,
                  () => setup.remove(id),
                ),
                choice(
                  Key('different-$id'),
                  l10n.duplicateNew,
                  () => setup.keepDuplicate(id),
                ),
              ),
            ],
            SetupQuestion.days => [
              choice(
                Key('chooseDays-$id'),
                l10n.chooseDaysButton,
                () => showSetupLineSheet(context, id, showDays: true),
              ),
              leaveOut(l10n.leaveOut),
            ],
            SetupQuestion.times => [
              choice(
                Key('chooseTimes-$id'),
                l10n.chooseTimes,
                () => showSetupLineSheet(context, id),
              ),
              leaveOut(l10n.leaveOut),
            ],
          },
        ],
      ),
    );
  }

  /// The likely names from the medicine list, and what was read, word for word.
  List<
    ({
      String label,
      String name,
      String? strength,
      String? form,
      String? candidateId,
    })
  >
  _names() {
    final extraction = line.extraction;
    if (extraction == null) return const [];
    final seen = <String>{};
    // With "70 mg" on the paper, do not put a 10 mg box within reach.
    String plain(String? strength) =>
        strength?.toLowerCase().replaceAll(RegExp(r'\s'), '') ?? '';
    final written = plain(extraction.readStrength);
    final sameStrength = extraction.candidates.where(
      (item) => written.isNotEmpty && plain(item.strength) == written,
    );
    final likely = sameStrength.isEmpty ? extraction.candidates : sameStrength;
    final shown = likely.take(3);
    // An eye drop next to tablets of the same name must say what it is.
    final mixed = shown.map((item) => item.dosageForm).toSet().length > 1;
    String kind(String? form) => mixed && form != null ? ' · $form' : '';
    return [
      for (final item in shown)
        (
          label:
              nameWithStrength(item.name, item.strength) +
              kind(item.dosageForm),
          name: item.name,
          strength: item.strength,
          form: item.dosageForm,
          candidateId: item.id,
        ),
      if (!extraction.isUnreadable)
        (
          label: nameWithStrength(
            extraction.readName!,
            extraction.readStrength,
          ),
          name: extraction.readName!,
          strength: extraction.readStrength,
          form: extraction.readForm,
          candidateId: null,
        ),
    ].where((option) => seen.add(option.label.toLowerCase())).toList();
  }
}
