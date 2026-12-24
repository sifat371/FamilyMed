import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/pick_chip.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class CorrectRecordScreen extends StatefulWidget {
  const CorrectRecordScreen({
    super.key,
    required this.doseId,
    required this.repository,
    required this.initialStatus,
    this.historyDose,
  });

  final String doseId;
  final DoseRepository repository;
  final String initialStatus;
  final DoseProjection? historyDose;

  @override
  State<CorrectRecordScreen> createState() => _CorrectRecordScreenState();
}

class _CorrectRecordScreenState extends State<CorrectRecordScreen> {
  final _reasonController = TextEditingController();
  late String _status;
  DateTime? _effectiveAt;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    // Most forgotten answers were taken on time.
    final now = DateTime.now();
    final scheduled = widget.historyDose?.scheduledAt.toLocal();
    _effectiveAt = scheduled == null || scheduled.isAfter(now)
        ? now
        : scheduled;
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _pickEffectiveAt() async {
    final current = _effectiveAt ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (time == null) return;
    setState(() {
      _effectiveAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  String _effectiveAtLabel(BuildContext context) {
    final value = _effectiveAt;
    if (value == null) return '';
    final date = MaterialLocalizations.of(context).formatMediumDate(value);
    final time = formatTime12h(context, TimeOfDay.fromDateTime(value));
    return '$date, $time';
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final effectiveAt = _effectiveAt;
    if (effectiveAt == null) {
      setState(() => _error = l10n.invalidCorrectionTime);
      return;
    }
    final now = DateTime.now().toUtc();
    final effectiveUtc = effectiveAt.toUtc();
    if (effectiveUtc.isAfter(now)) {
      setState(() => _error = l10n.invalidCorrectionTime);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final occurredAt = now;
      await widget.repository.correct(
        widget.doseId,
        occurredAt: occurredAt,
        newStatus: _status,
        effectiveAt: effectiveUtc,
        reason: _reasonController.text.trim().isEmpty
            ? null
            : _reasonController.text.trim(),
        historyDose: widget.historyDose,
      );
      if (mounted) Navigator.of(context).maybePop();
    } on Object {
      if (mounted) setState(() => _error = l10n.networkError);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.correctRecord)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            PickChips(
              children: [
                PickChip(
                  key: const Key('correctTaken'),
                  label: l10n.takenStatus,
                  selected: _status == 'taken',
                  onTap: _saving
                      ? null
                      : () => setState(() => _status = 'taken'),
                ),
                PickChip(
                  key: const Key('correctNotTaken'),
                  label: l10n.missedShort,
                  selected: _status != 'taken',
                  onTap: _saving
                      ? null
                      : () => setState(() => _status = 'skipped'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            InkWell(
              key: const Key('effectiveAtField'),
              onTap: _saving ? null : _pickEffectiveAt,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.correctionEffectiveAt,
                  suffixIcon: const Icon(Icons.event_outlined),
                ),
                child: Text(_effectiveAtLabel(context)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonController,
              enabled: !_saving,
              decoration: InputDecoration(labelText: l10n.correctionReason),
            ),
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!)],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(l10n.saveCorrection),
            ),
          ],
        ),
      ),
    );
  }
}
