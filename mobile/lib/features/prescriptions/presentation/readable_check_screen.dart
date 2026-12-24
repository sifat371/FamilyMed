import 'dart:io';

import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _ReadCheck { checking, foundText, littleText, failed }

class ReadableCheckScreen extends ConsumerStatefulWidget {
  const ReadableCheckScreen({
    super.key,
    required this.memberId,
    required this.input,
  });

  final String memberId;
  final PrescriptionScanInput input;

  @override
  ConsumerState<ReadableCheckScreen> createState() =>
      _ReadableCheckScreenState();
}

class _ReadableCheckScreenState extends ConsumerState<ReadableCheckScreen> {
  _ReadCheck _check = _ReadCheck.checking;
  String? _ocrText;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_checkReadability);
  }

  /// The hint is derived from the real on-device OCR result, never assumed.
  Future<void> _checkReadability() async {
    try {
      final result = await ref
          .read(prescriptionTextReaderProvider)
          .readImage(widget.input.imagePath);
      if (!mounted) return;
      setState(() {
        _ocrText = result.text;
        _check = result.foundText
            ? _ReadCheck.foundText
            : _ReadCheck.littleText;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _ocrText = null;
        _check = _ReadCheck.failed;
      });
    }
  }

  /// Retake and back both leave the check screen, which removes the temporary copy.
  void _retake() {
    context.pop();
  }

  void _continue() {
    final ocrText = _ocrText;
    final next = ocrText == null
        ? widget.input
        : widget.input.withOcrText(ocrText);
    // Replace, so backing out of processing returns to scan, never to a removed photo.
    context.pushReplacement(
      '/family/${widget.memberId}/prescriptions/process',
      extra: next,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final checking = _check == _ReadCheck.checking;
    final (hint, hintColor, hintBackground) = switch (_check) {
      _ReadCheck.checking => (
        l10n.rxHintChecking,
        FamilyMedColors.textSecondary,
        FamilyMedColors.surface,
      ),
      _ReadCheck.foundText => (
        l10n.rxHintFoundText,
        FamilyMedColors.success,
        FamilyMedColors.successSoft,
      ),
      _ReadCheck.littleText => (
        l10n.rxHintLittleText,
        FamilyMedColors.warning,
        FamilyMedColors.warningSoft,
      ),
      _ReadCheck.failed => (
        l10n.rxHintCheckFailed,
        FamilyMedColors.warning,
        FamilyMedColors.warningSoft,
      ),
    };

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref
              .read(prescriptionTempStoreProvider)
              .delete(widget.input.imagePath);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.rxReadableTitle)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: FamilyMedColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: FamilyMedColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            key: const Key('readableZoom'),
                            minScale: 1,
                            maxScale: 5,
                            child: Image.file(
                              File(widget.input.imagePath),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Center(
                                child: Text(
                                  l10n.rxPreviewUnavailable,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          bottom: 12,
                          child: FamilyMedPill(label: l10n.rxPinchToZoom),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  key: const Key('readableHint'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: hintBackground,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: FamilyMedColors.border),
                  ),
                  child: Text(
                    hint,
                    style: textTheme.bodyMedium?.copyWith(color: hintColor),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('retakeButton'),
                        onPressed: _retake,
                        child: Text(l10n.rxRetake),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const Key('readableContinue'),
                        onPressed: checking ? null : _continue,
                        child: Text(l10n.continueLabel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
