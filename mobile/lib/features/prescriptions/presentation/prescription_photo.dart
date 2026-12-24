import 'dart:typed_data';

import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Original image in memory only, and gone when nobody looks at it.
final prescriptionImageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, prescriptionId) {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      return ref
          .watch(prescriptionRepositoryProvider)
          .fetchImageBytes(prescriptionId);
    });

/// The paper itself, large enough to compare with, over the list.
Future<void> showPrescriptionPhoto(
  BuildContext context,
  String prescriptionId,
) => showFamilyMedSheet<void>(
  context,
  builder: (_) => _Photo(prescriptionId: prescriptionId),
);

class _Photo extends ConsumerWidget {
  const _Photo({required this.prescriptionId});

  final String prescriptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final photo = ref.watch(prescriptionImageBytesProvider(prescriptionId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * .58,
          child: photo.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(child: Text(l10n.rxOriginalUnavailable)),
            data: (bytes) => ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: const Color(0xFF14110E),
                child: InteractiveViewer(
                  key: const Key('photoZoom'),
                  maxScale: 5,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.closeLabel),
        ),
      ],
    );
  }
}
