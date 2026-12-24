import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/presentation/family_relationship_label.dart';
import 'package:familymed/features/medications/data/medication_lifecycle_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_list_screen.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class MemberProfileScreen extends ConsumerWidget {
  const MemberProfileScreen({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final member = ref.watch(familyMemberProvider(memberId));
    final medications = ref.watch(memberMedicationsProvider(memberId));

    return Scaffold(
      appBar: AppBar(
        title: Text(member.valueOrNull?.name ?? ''),
        actions: [
          IconButton(
            tooltip: l10n.editFamilyMember,
            onPressed: () => context.push('/family/$memberId/edit'),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: member.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => FamilyMedLoadError(
            onRetry: () => ref.invalidate(familyMemberProvider(memberId)),
          ),
          data: (value) {
            final medicationItems =
                medications.asData?.value ?? const <MemberMedication>[];
            final hasMedications = medicationItems.isNotEmpty;

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: [
                FamilyMedSoftCard(
                  child: Row(
                    children: [
                      FamilyMedAvatar(
                        name: value.name,
                        size: 52,
                        onSoftCard: true,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${familyRelationshipLabel(l10n, value.relationship)}'
                              ' • ${value.preferredLanguage == 'bn' ? l10n.banglaLanguage : l10n.englishLanguage}',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: FamilyMedColors.textSecondary,
                                  ),
                            ),
                            if (medications.hasValue) ...[
                              const SizedBox(height: 2),
                              Text(
                                l10n.activeMedicineCount(
                                  medicationItems
                                      .where((item) => item.status == 'active')
                                      .length,
                                ),
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(
                                      color: FamilyMedColors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasMedications) ...[
                  const SizedBox(height: 16),
                  for (final item in medicationItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MedicationCard(medication: item),
                    ),
                ],
                const SizedBox(height: 18),
                FamilyMedSectionLabel(l10n.addMedicineSection),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const Key('scanPrescriptionButton'),
                  onPressed: () =>
                      context.push('/family/$memberId/prescriptions/new'),
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: Text(l10n.rxScanPrescription),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('addManuallyButton'),
                  onPressed: () =>
                      context.push('/family/$memberId/medications/new'),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.addManually),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.youStayInControl,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n.aiSuggestionSafety,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: FamilyMedColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!hasMedications) ...[
                  const SizedBox(height: 18),
                  medications.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Column(
                      children: [
                        Text(l10n.networkError),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => ref.invalidate(
                            memberMedicationsProvider(memberId),
                          ),
                          icon: const Icon(Icons.refresh),
                          label: Text(l10n.retry),
                        ),
                      ],
                    ),
                    data: (items) =>
                        _EmptyMedicationCard(label: l10n.noMedicinesYet),
                  ),
                ],
                const SizedBox(height: 18),
                PrescriptionsSummary(memberId: memberId),
                const SizedBox(height: 14),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _LinkRow(
                        icon: Icons.history,
                        label: l10n.historyTitle,
                        onTap: () => context.push('/family/$memberId/history'),
                      ),
                      const Divider(height: 1),
                      _LinkRow(
                        icon: Icons.notifications_outlined,
                        label: l10n.reminderSettings,
                        onTap: () =>
                            context.push('/family/$memberId/reminders'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 56,
    leading: Icon(icon, color: FamilyMedColors.primary),
    title: Text(label, style: Theme.of(context).textTheme.bodyLarge),
    trailing: const Icon(Icons.chevron_right, color: FamilyMedColors.primary),
    onTap: onTap,
  );
}

class _EmptyMedicationCard extends StatelessWidget {
  const _EmptyMedicationCard({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.medication_outlined, size: 36),
            const SizedBox(height: 12),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}

class _MedicationCard extends ConsumerStatefulWidget {
  const _MedicationCard({required this.medication});

  final MemberMedication medication;

  @override
  ConsumerState<_MedicationCard> createState() => _MedicationCardState();
}

class _MedicationCardState extends ConsumerState<_MedicationCard> {
  bool _working = false;

  Future<void> _runLifecycle(Future<MemberMedication> Function() action) async {
    if (_working) return;
    setState(() => _working = true);
    final medication = widget.medication;
    final l10n = AppLocalizations.of(context);
    try {
      await action();
      try {
        await ref.read(reminderCoordinatorProvider).refresh();
      } on Object {
        // Medication state is already canonical; local reminders reconcile later.
      }
      ref.invalidate(memberMedicationsProvider(medication.familyMemberId));
      ref.invalidate(todayProvider);
    } on ApiError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.networkError)));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _pause() {
    return _runLifecycle(
      () => ref
          .read(medicationLifecycleRepositoryProvider)
          .pause(widget.medication.id),
    );
  }

  Future<void> _resume() {
    return _runLifecycle(
      () => ref
          .read(medicationLifecycleRepositoryProvider)
          .resume(widget.medication.id),
    );
  }

  Future<void> _end() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.endMedicineTitle),
        content: Text(l10n.endMedicineBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.endMedicine),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runLifecycle(
      () => ref
          .read(medicationLifecycleRepositoryProvider)
          .end(widget.medication.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medication = widget.medication;
    final l10n = AppLocalizations.of(context);
    final details = [
      if (medication.strength != null && medication.strength!.isNotEmpty)
        medication.strength!,
      if (medication.dosageForm != null && medication.dosageForm!.isNotEmpty)
        medication.dosageForm!,
    ].join(' • ');
    final canEditRoutine =
        medication.status == 'draft' ||
        medication.status == 'active' ||
        medication.status == 'paused';

    final needsRoutine = medication.status == 'draft';
    final (soft, strong) = switch (medication.status) {
      'active' => (FamilyMedColors.successSoft, FamilyMedColors.success),
      'draft' => (FamilyMedColors.warningSoft, FamilyMedColors.warning),
      _ => (FamilyMedColors.appBackground, FamilyMedColors.textSecondary),
    };
    void openRoutine() => context.push(
      medication.prescriptionId != null
          ? '/prescriptions/${medication.prescriptionId}/medications/${medication.id}/routine'
          : '/family/${medication.familyMemberId}/medications/${medication.id}/routine',
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        medication.displayName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          details,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                PopupMenuButton<VoidCallback>(
                  key: Key('medicationMenu-${medication.id}'),
                  tooltip: l10n.moreActions,
                  enabled: !_working,
                  icon: const Icon(
                    Icons.more_vert,
                    color: FamilyMedColors.textSecondary,
                  ),
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => context.push(
                        '/family/${medication.familyMemberId}/medications/${medication.id}/edit',
                      ),
                      child: Text(l10n.editMedicine),
                    ),
                    if (medication.status == 'active')
                      PopupMenuItem(
                        key: Key('pauseMedication-${medication.id}'),
                        value: _pause,
                        child: Text(l10n.pauseMedicine),
                      ),
                    if (medication.status == 'paused')
                      PopupMenuItem(
                        key: Key('resumeMedication-${medication.id}'),
                        value: _resume,
                        child: Text(l10n.resumeMedicine),
                      ),
                    if (medication.status == 'active' ||
                        medication.status == 'paused')
                      PopupMenuItem(
                        key: Key('endMedication-${medication.id}'),
                        value: _end,
                        child: Text(
                          l10n.endMedicine,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FamilyMedPill(
                  label: _medicationStatusLabel(l10n, medication.status),
                  backgroundColor: soft,
                  foregroundColor: strong,
                ),
                if (canEditRoutine && !needsRoutine)
                  TextButton.icon(
                    key: Key('routineAction-${medication.id}'),
                    onPressed: _working ? null : openRoutine,
                    icon: const Icon(Icons.schedule_rounded, size: 20),
                    label: Text(l10n.editRoutine),
                  ),
              ],
            ),
            if (needsRoutine) ...[
              if (medication.prescriptionId != null) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.rxWaitingForRoutine,
                  key: Key('waitingRoutine-${medication.id}'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.icon(
                  key: Key('routineAction-${medication.id}'),
                  onPressed: _working ? null : openRoutine,
                  icon: const Icon(Icons.schedule_rounded, size: 20),
                  label: Text(l10n.setRoutine),
                ),
              ),
            ],
            if (_working) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }

  String _medicationStatusLabel(AppLocalizations l10n, String status) {
    return switch (status) {
      'draft' => l10n.draftStatus,
      'active' => l10n.activeStatus,
      'paused' => l10n.pausedStatus,
      'completed' => l10n.completedStatus,
      'ended' => l10n.endedStatus,
      _ => status,
    };
  }
}
