import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

class ScanPrescriptionScreen extends ConsumerStatefulWidget {
  const ScanPrescriptionScreen({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<ScanPrescriptionScreen> createState() =>
      _ScanPrescriptionScreenState();
}

class _ScanPrescriptionScreenState
    extends ConsumerState<ScanPrescriptionScreen> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  /// Android may kill the app while the camera is open; the photo is kept and handed back here.
  Future<void> _recoverLostPhoto() async {
    if (!mounted) return;
    final path = await ref
        .read(prescriptionImagePickerProvider)
        .retrieveLostPath();
    if (path == null || !mounted) return;
    _openCheck(path);
  }

  /// Moves the photo into our temp store first, so every later cleanup has a known file to remove.
  Future<void> _openCheck(String path) async {
    final creationId = const Uuid().v4();
    final adopted = await ref
        .read(prescriptionTempStoreProvider)
        .adopt(path, creationId);
    if (!mounted) return;
    context.push(
      '/family/${widget.memberId}/prescriptions/check',
      extra: PrescriptionScanInput(imagePath: adopted, creationId: creationId),
    );
  }

  Future<void> _take(Future<String?> Function() source) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await source();
      if (path == null || !mounted) return; // cancelled
      _openCheck(path);
    } on PrescriptionPickException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.failure) {
          PickFailure.cameraPermission => l10n.rxCameraPermissionDenied,
          PickFailure.cameraUnavailable => l10n.rxCameraUnavailable,
          PickFailure.galleryUnavailable => l10n.rxPickFailed,
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final member = ref.watch(familyMemberProvider(widget.memberId));
    final name = member.asData?.value.name ?? '';
    final title = name.isEmpty
        ? l10n.rxScanTitleGeneric
        : l10n.rxScanTitle(name);

    return Scaffold(
      appBar: AppBar(title: Text(title, key: const Key('scanTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Container(
              key: const Key('scanFrame'),
              height: 300,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: FamilyMedColors.primarySoft,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: FamilyMedColors.primary, width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.document_scanner_outlined,
                    size: 40,
                    color: FamilyMedColors.primary,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    l10n.rxFrameHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: FamilyMedColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FamilyMedSoftCard(
              color: FamilyMedColors.surface,
              child: Text(
                l10n.rxScanGuidance,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: const Key('scanError'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('captureButton'),
              onPressed: _busy
                  ? null
                  : () => _take(
                      ref.read(prescriptionImagePickerProvider).capture,
                    ),
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(l10n.rxCapture),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('galleryButton'),
              onPressed: _busy
                  ? null
                  : () => _take(
                      ref.read(prescriptionImagePickerProvider).pickFromGallery,
                    ),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(l10n.rxChooseFromGallery),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.rxPrivacyNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: FamilyMedColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () =>
                  context.push('/family/${widget.memberId}/medications/new'),
              child: Text(l10n.addManually),
            ),
          ],
        ),
      ),
    );
  }
}
