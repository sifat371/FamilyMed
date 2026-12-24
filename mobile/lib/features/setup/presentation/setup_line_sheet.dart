import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/medications/presentation/medicine_name_sheet.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/presentation/plan_editor.dart';
import 'package:familymed/features/setup/data/setup_controller.dart';
import 'package:familymed/features/setup/domain/setup_line.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Times, amount, food and days of one line, before anything is saved.
Future<void> showSetupLineSheet(
  BuildContext context,
  String creationId, {
  bool showDays = false,
}) => showFamilyMedSheet<void>(
  context,
  builder: (_) => _SetupLineSheet(creationId: creationId, showDays: showDays),
);

class _SetupLineSheet extends ConsumerStatefulWidget {
  const _SetupLineSheet({required this.creationId, required this.showDays});

  final String creationId;
  final bool showDays;

  @override
  ConsumerState<_SetupLineSheet> createState() => _SetupLineSheetState();
}

class _SetupLineSheetState extends ConsumerState<_SetupLineSheet> {
  late final SetupLine _line = ref
      .read(setupProvider)
      .lines
      .firstWhere((line) => line.creationId == widget.creationId);
  late var _plan = _line.plan;
  bool _renamed = false;
  String? _error;

  Future<void> _rename() async {
    final picked = await pickMedicineName(context, initial: _plan.fullName);
    if (picked == null || !mounted) return;
    setState(() {
      _renamed = true;
      _plan = _plan.renamed(
        picked.name,
        strength: picked.strength,
        form: picked.form,
      );
    });
  }

  Future<void> _done() async {
    final l10n = AppLocalizations.of(context);
    if (_plan.times.isEmpty || !_plan.repeat.isComplete) {
      setState(
        () => _error = _plan.times.isEmpty
            ? l10n.pickOneTime
            : l10n.chooseDaysError,
      );
      return;
    }
    // A weekly medicine taken daily can be dangerous. Never a silent choice.
    if (_line.writtenAsNonDaily &&
        _plan.repeat.kind == RepeatKind.daily &&
        !await _confirmDaily()) {
      return;
    }
    if (!mounted) return;
    final setup = ref.read(setupProvider.notifier);
    if (_renamed) {
      setup.setName(
        widget.creationId,
        _plan.name,
        strength: _plan.strength,
        form: _plan.form,
      );
    }
    setup.setPlan(widget.creationId, _plan);
    Navigator.of(context).pop();
  }

  Future<bool> _confirmDaily() async {
    final l10n = AppLocalizations.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.rxDailyWarningTitle),
        content: Text(l10n.rxDailyWarningBody(_plan.rawInstruction ?? '')),
        actions: [
          TextButton(
            key: const Key('saveAsDaily'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.rxSaveAsDaily),
          ),
          FilledButton(
            key: const Key('cancelDaily'),
            style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.rxDailyGoBack),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final written = _plan.rawInstruction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_plan.fullName, style: text.titleLarge),
        if (written != null)
          Text(l10n.writtenAs(written), style: text.bodySmall),
        const SizedBox(height: 14),
        PlanEditor(
          plan: _plan,
          open: widget.showDays,
          onChanged: (plan) => setState(() {
            _plan = plan;
            _error = null;
          }),
        ),
        ButtonPair(
          OutlinedButton(
            key: const Key('renameLine'),
            onPressed: _rename,
            child: Text(l10n.fixName, textAlign: TextAlign.center),
          ),
          OutlinedButton(
            key: const Key('removeLine'),
            onPressed: () {
              ref.read(setupProvider.notifier).remove(widget.creationId);
              Navigator.of(context).pop();
            },
            child: Text(l10n.removeShort),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const Key('planError'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 10),
        FilledButton(
          key: const Key('planDone'),
          onPressed: _done,
          child: Text(l10n.doneLabel),
        ),
      ],
    );
  }
}
