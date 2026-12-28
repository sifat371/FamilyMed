import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_list_screen.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_photo.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class PrescriptionDetailScreen extends ConsumerWidget {
  const PrescriptionDetailScreen({super.key, required this.prescriptionId});

  final String prescriptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final detail = ref.watch(prescriptionDetailProvider(prescriptionId));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.rxDetailTitle),
        actions: [
          detail.maybeWhen(
            data: (value) => !ref.watch(canChangeProvider(value.familyMemberId))
                ? const SizedBox.shrink()
                : IconButton(
                    key: const Key('deletePrescription'),
                    tooltip: l10n.rxDeletePrescription,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(context, ref, value),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        child: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: OutlinedButton.icon(
              onPressed: () =>
                  ref.invalidate(prescriptionDetailProvider(prescriptionId)),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ),
          data: (value) => _Body(
            prescription: value,
            onDelete: () => _delete(context, ref, value),
          ),
        ),
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Prescription prescription,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.rxDeleteTitle),
        content: Text(l10n.rxDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirmDeletePrescription'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.rxDeletePrescription),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(prescriptionRepositoryProvider).delete(prescription.id);
      ref.invalidate(memberPrescriptionsProvider(prescription.familyMemberId));
      ref.invalidate(prescriptionDetailProvider(prescription.id));
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.rxDeleted)));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/family/${prescription.familyMemberId}/prescriptions');
      }
    } on ApiError catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.prescription, required this.onDelete});

  final Prescription prescription;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final confirmed = prescription.confirmedExtractions;
    final pending = prescription.pendingExtractions;
    final image = ref.watch(prescriptionImageBytesProvider(prescription.id));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Text(
          prescriptionStatusLabel(l10n, prescription.status),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 14),
        image.when(
          loading: () => const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) =>
              FamilyMedSoftCard(child: Text(l10n.rxDetailImageUnavailable)),
          data: (bytes) => Container(
            height: 240,
            clipBehavior: Clip.antiAlias,
            key: const Key('detailImage'),
            decoration: BoxDecoration(
              color: FamilyMedColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: FamilyMedColors.border),
            ),
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
        const SizedBox(height: 18),
        FamilyMedSectionLabel(l10n.rxConfirmedMedicines),
        const SizedBox(height: 8),
        if (confirmed.isEmpty)
          Text(l10n.rxNoConfirmedFromPrescription)
        else
          for (final item in confirmed)
            Card(
              child: ListTile(
                title: Text(item.readName ?? item.rawText),
                subtitle: Text(item.rawInstruction ?? ''),
              ),
            ),
        if (pending.isNotEmpty &&
            ref.watch(canChangeProvider(prescription.familyMemberId))) ...[
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('resumeReview'),
            onPressed: () =>
                context.push('/prescriptions/${prescription.id}/review'),
            child: Text(l10n.rxResumeReview),
          ),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(
          key: const Key('deletePrescriptionButton'),
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
          label: Text(l10n.rxDeletePrescription),
        ),
      ],
    );
  }
}
