import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

String prescriptionStatusLabel(AppLocalizations l10n, String status) {
  return switch (status) {
    'uploaded' => l10n.rxStatusUploaded,
    'processing' => l10n.rxStatusProcessing,
    'needs_review' => l10n.rxStatusNeedsReview,
    'verified' => l10n.rxStatusVerified,
    'failed' => l10n.rxStatusFailed,
    _ => status,
  };
}

String _dateLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year}';
}

class PrescriptionListScreen extends ConsumerWidget {
  const PrescriptionListScreen({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final member = ref.watch(familyMemberProvider(memberId));
    final items = ref.watch(memberPrescriptionsProvider(memberId));
    final name = member.asData?.value.name;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.rxHistoryTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('newPrescriptionFab'),
        onPressed: () => context.push('/family/$memberId/prescriptions/new'),
        icon: const Icon(Icons.document_scanner_outlined),
        label: Text(l10n.rxScanPrescription),
      ),
      body: SafeArea(
        child: items.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: OutlinedButton.icon(
              onPressed: () => ref.invalidate(memberPrescriptionsProvider(memberId)),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n.rxHistoryEmpty,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
              itemCount: list.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    name == null ? '' : l10n.rxHistoryFor(name),
                    style: Theme.of(context).textTheme.titleMedium,
                  );
                }
                final item = list[index - 1];
                return PrescriptionTile(prescription: item);
              },
            );
          },
        ),
      ),
    );
  }
}

class PrescriptionTile extends StatelessWidget {
  const PrescriptionTile({super.key, required this.prescription});

  final Prescription prescription;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      child: ListTile(
        key: Key('prescription-${prescription.id}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        title: Text(_dateLabel(prescription.createdAt)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(prescriptionStatusLabel(l10n, prescription.status)),
            Text(l10n.rxMedicineCount(prescription.medicineCount)),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/prescriptions/${prescription.id}'),
      ),
    );
  }
}

/// Compact profile entry: latest prescriptions plus a link to the full history.
class PrescriptionsSummary extends ConsumerWidget {
  const PrescriptionsSummary({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final items = ref.watch(memberPrescriptionsProvider(memberId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: FamilyMedSectionLabel(l10n.rxPrescriptionsSection)),
            TextButton(
              key: const Key('seeAllPrescriptions'),
              onPressed: () => context.push('/family/$memberId/prescriptions'),
              child: Text(l10n.rxSeeAll),
            ),
          ],
        ),
        const SizedBox(height: 6),
        items.when(
          // No spinner here: the profile must settle even while the list loads.
          loading: () => const SizedBox.shrink(),
          error: (_, _) => Text(l10n.networkError),
          data: (list) => list.isEmpty
              ? Text(
                  l10n.rxNoPrescriptions,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: FamilyMedColors.textSecondary,
                      ),
                )
              : Column(
                  children: [
                    for (final item in list.take(3))
                      PrescriptionTile(prescription: item),
                  ],
                ),
        ),
      ],
    );
  }
}
