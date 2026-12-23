import 'dart:async';
import 'dart:typed_data';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_errors.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

/// Original image in memory only. Auto-disposed when the screen goes away.
/// Creation ids per extraction, kept while the app runs. Leaving and returning to review reuses them,
/// so a confirm whose response was lost can never become a second medicine.
final confirmCreationIdsProvider = Provider<Map<String, String>>((ref) {
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return <String, String>{};
});

final prescriptionImageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, prescriptionId) {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      return ref
          .watch(prescriptionRepositoryProvider)
          .fetchImageBytes(prescriptionId);
    });

String _dateOnlyLabel(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day/$month/${value.year}';
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// Local editing state for one extraction card.
class _CardState {
  _CardState(this.extraction, this.creationId)
    : name = TextEditingController(text: extraction.readName ?? ''),
      strength = TextEditingController(text: extraction.readStrength ?? ''),
      form = TextEditingController(text: extraction.readForm ?? '') {
    startDate = _dateOnly(DateTime.now());
    final days = extraction.durationDays;
    // Suggested only; the user can change or clear it.
    endDate = days == null || days < 1
        ? null
        : startDate.add(Duration(days: days - 1));
    endDateSuggested = endDate != null;
  }

  PrescriptionExtraction extraction;

  /// Stable for this card so double taps and retries of a lost response never duplicate.
  final String creationId;
  final TextEditingController name;
  final TextEditingController strength;
  final TextEditingController form;
  late DateTime startDate;
  DateTime? endDate;
  bool endDateSuggested = false;
  bool busy = false;
  bool leftForLater = false;
  String? error;

  void dispose() {
    name.dispose();
    strength.dispose();
    form.dispose();
  }
}

class ReviewPrescriptionScreen extends ConsumerStatefulWidget {
  const ReviewPrescriptionScreen({super.key, required this.prescriptionId});

  final String prescriptionId;

  @override
  ConsumerState<ReviewPrescriptionScreen> createState() =>
      _ReviewPrescriptionScreenState();
}

class _ReviewPrescriptionScreenState
    extends ConsumerState<ReviewPrescriptionScreen> {
  final Map<String, _CardState> _cards = <String, _CardState>{};
  bool _initialized = false;
  String? _memberId;

  @override
  void dispose() {
    for (final card in _cards.values) {
      card.dispose();
    }
    super.dispose();
  }

  void _initialize(Prescription prescription) {
    if (_initialized) return;
    _initialized = true;
    _memberId = prescription.familyMemberId;
    for (final extraction in prescription.extractions) {
      final ids = ref.read(confirmCreationIdsProvider);
      _cards[extraction.id] = _CardState(
        extraction,
        ids.putIfAbsent(extraction.id, () => const Uuid().v4()),
      );
    }
  }

  int get _confirmedCount =>
      _cards.values.where((card) => card.extraction.isConfirmed).length;

  int get _pendingCount => _cards.values
      .where((card) => card.extraction.isPending && !card.leftForLater)
      .length;

  int get _leftCount => _cards.values
      .where((card) => card.extraction.isPending && card.leftForLater)
      .length;

  /// Shows a friendly message. Stale-state errors reload the server state, keeping unsaved text.
  void _onCardError(_CardState card, ApiError error) {
    final message = prescriptionErrorMessage(
      AppLocalizations.of(context),
      error,
    );
    const staleCodes = {
      'EXTRACTION_ALREADY_RESOLVED',
      'EXTRACTION_IN_PROGRESS',
      'EXTRACTION_NOT_FOUND',
      'PRESCRIPTION_NOT_FOUND',
    };
    final stale = staleCodes.contains(error.code) || error.statusCode == 404;
    if (!stale) {
      _setBusy(card, false, error: message);
      return;
    }
    _setBusy(card, false);
    unawaited(_reload(cardId: card.extraction.id, message: message));
  }

  /// Re-reads the prescription and reconciles cards. Unsaved text on other cards is kept.
  Future<void> _reload({String? cardId, String? message}) async {
    try {
      final fresh = await ref
          .read(prescriptionRepositoryProvider)
          .getPrescription(widget.prescriptionId);
      if (!mounted) return;
      setState(() {
        final freshIds = <String>{};
        final ids = ref.read(confirmCreationIdsProvider);
        for (final extraction in fresh.extractions) {
          freshIds.add(extraction.id);
          final existing = _cards[extraction.id];
          if (existing == null) {
            _cards[extraction.id] = _CardState(
              extraction,
              ids.putIfAbsent(extraction.id, () => const Uuid().v4()),
            );
          } else {
            existing.extraction = extraction;
            existing.busy = false;
            existing.error = null;
          }
        }
        for (final id in _cards.keys.toList()) {
          if (!freshIds.contains(id)) _cards.remove(id)!.dispose();
        }
        if (cardId != null && message != null) {
          _cards[cardId]?.error = message;
        }
      });
    } on ApiError catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(prescriptionErrorMessage(l10n, error))),
      );
    }
  }

  void _setBusy(_CardState card, bool value, {String? error}) {
    if (!mounted) return;
    setState(() {
      card.busy = value;
      card.error = error;
    });
  }

  Future<void> _select(_CardState card, String? candidateId) async {
    if (card.busy || card.extraction.isConfirmed) return;
    _setBusy(card, true);
    try {
      final updated = await ref
          .read(prescriptionRepositoryProvider)
          .selectCandidate(card.extraction.id, candidateId: candidateId);
      if (!mounted) return;
      setState(() {
        card.extraction = _merge(card.extraction, updated);
        final match = candidateId == null
            ? null
            : card.extraction.selectedCandidate;
        if (match != null) {
          // The user chose a suggestion: fill the editable fields from it. Still not confirmed.
          card.name.text = match.name;
          card.strength.text = match.strength ?? '';
          card.form.text = match.dosageForm ?? '';
        }
      });
    } on ApiError catch (error) {
      _onCardError(card, error);
      return;
    }
    _setBusy(card, false);
  }

  /// The select/reject endpoints return the extraction without the candidate list; keep what we have.
  PrescriptionExtraction _merge(
    PrescriptionExtraction old,
    PrescriptionExtraction fresh,
  ) {
    return PrescriptionExtraction(
      id: fresh.id,
      prescriptionId: fresh.prescriptionId,
      position: fresh.position,
      rawText: fresh.rawText,
      confidence: fresh.confidence,
      status: fresh.status,
      readName: fresh.readName ?? old.readName,
      readStrength: fresh.readStrength ?? old.readStrength,
      readForm: fresh.readForm ?? old.readForm,
      rawInstruction: fresh.rawInstruction ?? old.rawInstruction,
      mealRelation: fresh.mealRelation,
      durationDays: fresh.durationDays ?? old.durationDays,
      selectedCandidateId: fresh.selectedCandidateId,
      memberMedicationId: fresh.memberMedicationId ?? old.memberMedicationId,
      candidates: fresh.candidates.isEmpty ? old.candidates : fresh.candidates,
    );
  }

  Future<void> _confirm(_CardState card) async {
    if (card.busy || card.extraction.isConfirmed) return;
    final l10n = AppLocalizations.of(context);
    final name = card.name.text.trim();
    if (name.isEmpty) {
      _setBusy(card, false, error: l10n.requiredFieldError);
      return;
    }
    final endDate = card.endDate;
    if (endDate != null && endDate.isBefore(card.startDate)) {
      _setBusy(card, false, error: l10n.invalidDateRange);
      return;
    }
    if (!await _confirmIfDuplicate(name)) return;
    if (!mounted || card.busy || card.extraction.isConfirmed) return;
    _setBusy(card, true);
    try {
      final result = await ref
          .read(prescriptionRepositoryProvider)
          .confirm(
            card.extraction.id,
            creationId: card.creationId,
            displayName: name,
            strength: card.strength.text,
            dosageForm: card.form.text,
            startDate: card.startDate,
            endDate: endDate,
          );
      if (!mounted) return;
      setState(() {
        card.extraction = _merge(card.extraction, result.extraction);
        card.busy = false;
        card.error = null;
        card.leftForLater = false;
      });
      final memberId = _memberId;
      if (memberId != null) {
        ref.invalidate(memberMedicationsProvider(memberId));
      }
    } on ApiError catch (error) {
      _onCardError(card, error);
    }
  }

  /// Scanning the same paper twice must not quietly double someone's reminders.
  Future<bool> _confirmIfDuplicate(String name) async {
    final memberId = _memberId;
    if (memberId == null) return true;
    final List<MemberMedication> current;
    try {
      current = await ref.read(memberMedicationsProvider(memberId).future);
    } on Object {
      return true; // The check is a courtesy; confirming reports its own errors.
    }
    if (!mounted) return false;
    final wanted = name.toLowerCase();
    final exists = current.any(
      (item) =>
          item.status != 'ended' &&
          item.displayName.trim().toLowerCase() == wanted,
    );
    if (!exists) return true;
    final l10n = AppLocalizations.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.rxDuplicateTitle(name)),
        content: Text(l10n.rxDuplicateBody),
        actions: [
          TextButton(
            key: const Key('addDuplicate'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.rxDuplicateAdd),
          ),
          FilledButton(
            key: const Key('cancelDuplicate'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.rxDailyGoBack),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _reject(_CardState card) async {
    if (card.busy || card.extraction.isConfirmed) return;
    _setBusy(card, true);
    try {
      final updated = await ref
          .read(prescriptionRepositoryProvider)
          .reject(card.extraction.id);
      if (!mounted) return;
      setState(() {
        card.extraction = _merge(card.extraction, updated);
        card.busy = false;
      });
    } on ApiError catch (error) {
      _onCardError(card, error);
    }
  }

  Future<void> _pickDate(_CardState card, {required bool isEnd}) async {
    final initial = isEnd ? (card.endDate ?? card.startDate) : card.startDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isEnd) {
        card.endDate = _dateOnly(picked);
        card.endDateSuggested = false;
      } else {
        card.startDate = _dateOnly(picked);
      }
    });
  }

  void _continueToRoutines() {
    final id = widget.prescriptionId;
    final confirmed = _cards.values
        .where((card) => card.extraction.isConfirmed)
        .map((card) => card.extraction)
        .toList(growable: false);
    if (confirmed.isEmpty) {
      final memberId = _memberId;
      if (memberId != null) context.go('/family/$memberId');
      return;
    }
    ref.invalidate(prescriptionDetailProvider(id));
    context.go('/prescriptions/$id/routines/0');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prescription = ref.watch(
      prescriptionDetailProvider(widget.prescriptionId),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.rxHumanVerification)),
      body: SafeArea(
        child: prescription.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _LoadError(
            onRetry: () => ref.invalidate(
              prescriptionDetailProvider(widget.prescriptionId),
            ),
          ),
          data: (value) {
            _initialize(value);
            return _buildBody(context, l10n, value);
          },
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    Prescription prescription,
  ) {
    final memberName =
        ref
            .watch(familyMemberProvider(prescription.familyMemberId))
            .asData
            ?.value
            .name ??
        '';
    final cards = _cards.values.toList(growable: false);
    final canContinue = _pendingCount == 0;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              FamilyMedPill(
                label: l10n.rxHumanVerification,
                backgroundColor: FamilyMedColors.warningSoft,
                foregroundColor: FamilyMedColors.warning,
              ),
              const SizedBox(height: 14),
              Text(
                memberName.isEmpty
                    ? l10n.rxReviewTitleGeneric
                    : l10n.rxReviewTitle(memberName),
                style: Theme.of(context).textTheme.headlineMedium,
                key: const Key('reviewTitle'),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.rxReviewSubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: FamilyMedColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              FamilyMedSoftCard(
                key: const Key('reviewCompletenessNote'),
                color: FamilyMedColors.warningSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.rxCheckEveryMedicine,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 6),
                    if (_memberId != null)
                      TextButton(
                        key: const Key('reviewAddManually'),
                        onPressed: () => context.push(
                          '/family/${prescription.familyMemberId}/medications/new',
                        ),
                        child: Text(l10n.addManually),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _OriginalImageButton(prescriptionId: prescription.id),
              const SizedBox(height: 14),
              if (cards.isEmpty)
                FamilyMedSoftCard(child: Text(l10n.rxNoExtractions))
              else
                for (final card in cards)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ExtractionCard(
                      key: ValueKey('extraction-${card.extraction.id}'),
                      card: card,
                      onSelect: (candidateId) => _select(card, candidateId),
                      onConfirm: () => _confirm(card),
                      onReject: () => _reject(card),
                      onLeaveForLater: () => setState(() {
                        card.leftForLater = !card.leftForLater;
                      }),
                      onPickStart: () => _pickDate(card, isEnd: false),
                      onPickEnd: () => _pickDate(card, isEnd: true),
                      onClearEnd: () => setState(() {
                        card.endDate = null;
                        card.endDateSuggested = false;
                      }),
                      onChanged: () => setState(() {}),
                      onRefresh: () => _reload(),
                    ),
                  ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          decoration: const BoxDecoration(
            color: FamilyMedColors.surface,
            border: Border(top: BorderSide(color: FamilyMedColors.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.rxFooterCounts(_confirmedCount, _pendingCount),
                key: const Key('reviewCounts'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: FamilyMedColors.textSecondary,
                ),
              ),
              if (_leftCount > 0)
                Text(
                  l10n.rxLeftForLaterCount(_leftCount),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (!canContinue) ...[
                const SizedBox(height: 4),
                Text(
                  l10n.rxContinueBlocked,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: FamilyMedColors.warning,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('reviewContinue'),
                onPressed: canContinue ? _continueToRoutines : null,
                child: Text(l10n.rxConfirmAndContinue),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.networkError),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.retry),
          ),
        ],
      ),
    );
  }
}

class _OriginalImageButton extends ConsumerWidget {
  const _OriginalImageButton({required this.prescriptionId});

  final String prescriptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final image = ref.watch(prescriptionImageBytesProvider(prescriptionId));
    return image.when(
      loading: () => const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => FamilyMedSoftCard(
        child: Row(
          children: [
            Expanded(child: Text(l10n.rxOriginalUnavailable)),
            TextButton(
              onPressed: () => ref.invalidate(
                prescriptionImageBytesProvider(prescriptionId),
              ),
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
      data: (bytes) => GestureDetector(
        key: const Key('originalImage'),
        onTap: () => showDialog<void>(
          context: context,
          builder: (dialogContext) => Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: Text(l10n.rxOriginalPrescription),
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
              body: InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
              ),
            ),
          ),
        ),
        child: Container(
          height: 200,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: FamilyMedColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: FamilyMedColors.border),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: FamilyMedPill(label: l10n.rxZoomOriginal),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtractionCard extends ConsumerStatefulWidget {
  const _ExtractionCard({
    super.key,
    required this.card,
    required this.onSelect,
    required this.onConfirm,
    required this.onReject,
    required this.onLeaveForLater,
    required this.onPickStart,
    required this.onPickEnd,
    required this.onClearEnd,
    required this.onChanged,
    required this.onRefresh,
  });

  final _CardState card;
  final ValueChanged<String?> onSelect;
  final VoidCallback onConfirm;
  final VoidCallback onReject;
  final VoidCallback onLeaveForLater;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;
  final VoidCallback onClearEnd;
  final VoidCallback onChanged;
  final VoidCallback onRefresh;

  @override
  ConsumerState<_ExtractionCard> createState() => _ExtractionCardState();
}

class _ExtractionCardState extends ConsumerState<_ExtractionCard> {
  Timer? _debounce;
  List<MedicineSuggestion> _results = const <MedicineSuggestion>[];
  bool _searching = false;
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(value));
  }

  Future<void> _search(String value) async {
    if (value.trim().length < 2) {
      if (mounted) setState(() => _results = const <MedicineSuggestion>[]);
      return;
    }
    if (mounted) setState(() => _searching = true);
    try {
      final results = await ref
          .read(medicineSearchRepositoryProvider)
          .search(value);
      if (mounted) setState(() => _results = results);
    } on Object {
      if (mounted) setState(() => _results = const <MedicineSuggestion>[]);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _applySearchResult(MedicineSuggestion result) {
    final card = widget.card;
    card.name.text = result.brandName;
    card.strength.text = result.strength ?? '';
    card.form.text = result.dosageForm ?? '';
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final card = widget.card;
    final extraction = card.extraction;
    final textTheme = Theme.of(context).textTheme;

    if (extraction.isRejected) {
      return FamilyMedSoftCard(
        key: Key('extractionRemoved-${extraction.id}'),
        color: FamilyMedColors.surface,
        child: Text(
          l10n.rxRemovedFromPrescription,
          style: textTheme.bodyMedium?.copyWith(
            color: FamilyMedColors.textSecondary,
          ),
        ),
      );
    }

    final confirmed = extraction.isConfirmed;
    final unreadable = extraction.isUnreadable;
    final (
      confidenceLabel,
      confidenceColor,
      confidenceBg,
    ) = switch (extraction.confidence) {
      'likely' => (
        l10n.rxConfidenceLikely,
        FamilyMedColors.success,
        FamilyMedColors.successSoft,
      ),
      'unsure' => (
        l10n.rxConfidenceUnsure,
        FamilyMedColors.warning,
        FamilyMedColors.warningSoft,
      ),
      _ => (
        l10n.rxConfidenceUnreadable,
        FamilyMedColors.warning,
        FamilyMedColors.warningSoft,
      ),
    };

    return Card(
      key: Key('extractionCard-${extraction.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FamilyMedPill(
                  label: confidenceLabel,
                  backgroundColor: confidenceBg,
                  foregroundColor: confidenceColor,
                ),
                if (confirmed)
                  Semantics(
                    label: l10n.rxConfirmed,
                    child: FamilyMedPill(
                      label: '✓ ${l10n.rxConfirmed}',
                      backgroundColor: FamilyMedColors.successSoft,
                      foregroundColor: FamilyMedColors.success,
                    ),
                  )
                else if (card.leftForLater)
                  FamilyMedPill(label: l10n.rxLeftForLater)
                else if (extraction.status == 'selected')
                  Text(l10n.rxSelectedNotConfirmed, style: textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 12),
            if (extraction.readName == null && !confirmed) ...[
              const SizedBox(height: 6),
              Text(
                key: Key('typeNameRequired-${extraction.id}'),
                l10n.rxTypeNameRequired,
                style: textTheme.bodySmall?.copyWith(
                  color: FamilyMedColors.warning,
                ),
              ),
            ],
            Text(l10n.rxOriginalHandwriting, style: textTheme.labelMedium),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FamilyMedColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                extraction.rawText.isEmpty
                    ? l10n.rxNothingRead
                    : extraction.rawText,
                key: Key('rawText-${extraction.id}'),
                style: textTheme.bodyLarge,
              ),
            ),
            if (unreadable) ...[
              const SizedBox(height: 8),
              Text(
                l10n.rxCouldNotReadLine,
                style: textTheme.bodySmall?.copyWith(
                  color: FamilyMedColors.warning,
                ),
              ),
            ],
            if (extraction.candidates.isNotEmpty && !confirmed) ...[
              const SizedBox(height: 14),
              Text(
                l10n.rxSuggestedMatches,
                style: textTheme.labelLarge?.copyWith(color: FamilyMedColors.textPrimary),
              ),
              const SizedBox(height: 6),
              for (final candidate in extraction.candidates)
                _ChoiceTile(
                  key: Key('candidate-${candidate.id}'),
                  label: [candidate.name, candidate.strength]
                      .whereType<String>()
                      .join(' '),
                  // Same name and strength can be a tablet or a suppository.
                  detail: [candidate.dosageForm, candidate.genericName]
                      .whereType<String>()
                      .where((value) => value.isNotEmpty)
                      .join(' · '),
                  selected: extraction.selectedCandidateId == candidate.id,
                  enabled: !card.busy,
                  onTap: () => widget.onSelect(candidate.id),
                ),
              _ChoiceTile(
                key: Key('enterManually-${extraction.id}'),
                label: l10n.rxEnterManually,
                selected:
                    extraction.status == 'selected' &&
                    extraction.selectedCandidateId == null,
                enabled: !card.busy,
                onTap: () => widget.onSelect(null),
              ),
            ],
            const SizedBox(height: 14),
            _Field(
              controller: card.name,
              label: l10n.rxFieldName,
              enabled: !confirmed && !card.busy,
              fieldKey: Key('name-${extraction.id}'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Field(
                    controller: card.strength,
                    label: l10n.strengthLabel,
                    enabled: !confirmed && !card.busy,
                    fieldKey: Key('strength-${extraction.id}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Field(
                    controller: card.form,
                    label: l10n.dosageForm,
                    enabled: !confirmed && !card.busy,
                    fieldKey: Key('form-${extraction.id}'),
                  ),
                ),
              ],
            ),
            if (!confirmed) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                enabled: !card.busy,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  labelText: l10n.rxSearchMedicines,
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : const Icon(Icons.search),
                ),
              ),
              for (final result in _results)
                _ChoiceTile(
                  key: Key('searchResult-${result.id}'),
                  label: [
                    result.brandName,
                    result.strength,
                  ].whereType<String>().join(' '),
                  selected: false,
                  enabled: !card.busy,
                  icon: Icons.add_circle_outline,
                  onTap: () => _applySearchResult(result),
                ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _DateButton(
                    key: Key('startDate-${extraction.id}'),
                    label: l10n.startDate,
                    value: _dateOnlyLabel(card.startDate),
                    enabled: !confirmed && !card.busy,
                    onTap: widget.onPickStart,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DateButton(
                    key: Key('endDate-${extraction.id}'),
                    label: l10n.endDate,
                    value: card.endDate == null
                        ? l10n.rxNoEndDate
                        : _dateOnlyLabel(card.endDate!),
                    enabled: !confirmed && !card.busy,
                    onTap: widget.onPickEnd,
                  ),
                ),
              ],
            ),
            if (card.endDateSuggested && extraction.durationDays != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.rxEndDateSuggested(extraction.durationDays!),
                  style: textTheme.bodySmall?.copyWith(
                    color: FamilyMedColors.textSecondary,
                  ),
                ),
              ),
            if (!confirmed && card.endDate != null)
              TextButton(
                onPressed: card.busy ? null : widget.onClearEnd,
                child: Text(l10n.rxNoEndDate),
              ),
            if (card.error != null) ...[
              const SizedBox(height: 8),
              Text(
                card.error!,
                key: Key('cardError-${extraction.id}'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: Key('cardRefresh-${extraction.id}'),
                  onPressed: card.busy ? null : widget.onRefresh,
                  child: Text(l10n.rxRefresh),
                ),
              ),
            ],
            if (!confirmed) ...[
              const SizedBox(height: 12),
              FilledButton(
                key: Key('confirm-${extraction.id}'),
                onPressed: card.busy ? null : widget.onConfirm,
                child: card.busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.rxConfirmMedicine),
              ),
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    key: Key('leave-${extraction.id}'),
                    onPressed: card.busy ? null : widget.onLeaveForLater,
                    child: Text(
                      card.leftForLater
                          ? l10n.rxTakeBackToReview
                          : l10n.rxLeaveForLater,
                    ),
                  ),
                  TextButton(
                    key: Key('reject-${extraction.id}'),
                    onPressed: card.busy ? null : widget.onReject,
                    child: Text(
                      l10n.rxNotAMedicine,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.fieldKey,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final Key fieldKey;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      decoration: InputDecoration(labelText: label),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ),
    );
  }
}

/// Selectable row. Selection is a suggestion; only Confirm makes a medicine.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.icon,
    this.detail = '',
  });

  final String label;
  final String detail;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: selected
                  ? FamilyMedColors.primarySoft
                  : FamilyMedColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? FamilyMedColors.primary
                    : FamilyMedColors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon ??
                      (selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked),
                  size: 20,
                  color: FamilyMedColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: FamilyMedColors.textSecondary,
                          ),
                        ),
                    ],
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
