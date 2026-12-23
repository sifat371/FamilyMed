import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/prescriptions/presentation/cloud_consent_sheet.dart';
import 'package:familymed/features/prescriptions/presentation/readable_check_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _Stage { reading, uploading, extracting }

enum _Failure { offline, uploadFailed, extractionFailed, rateLimited, nothingFound }

class ProcessPrescriptionScreen extends ConsumerStatefulWidget {
  const ProcessPrescriptionScreen({
    super.key,
    required this.memberId,
    required this.input,
  });

  final String memberId;
  final PrescriptionScanInput input;

  @override
  ConsumerState<ProcessPrescriptionScreen> createState() =>
      _ProcessPrescriptionScreenState();
}

class _ProcessPrescriptionScreenState
    extends ConsumerState<ProcessPrescriptionScreen> {
  _Stage _stage = _Stage.reading;
  _Failure? _failure;
  bool _busy = false;
  bool _cloudAvailable = false;
  String? _prescriptionId;
  PrescriptionScanInput? _input;
  String _lastEngine = 'on_device';

  @override
  void initState() {
    super.initState();
    _input = widget.input;
    Future<void>.microtask(() async {
      final caps = await ref.read(scanCapabilitiesProvider.future);
      if (mounted) setState(() => _cloudAvailable = caps.cloudExtraction);
    });
    Future<void>.microtask(() => _run(engine: 'on_device'));
  }

  /// One pass: read (on-device only), upload once, extract. Retries reuse the same creation_id.
  Future<void> _run({required String engine, bool cloudConsent = false}) async {
    if (_busy) return;
    _lastEngine = engine;
    setState(() {
      _busy = true;
      _failure = null;
      _stage = engine == 'cloud' ? _Stage.extracting : _Stage.reading;
    });

    final repository = ref.read(prescriptionRepositoryProvider);
    try {
      String? ocrText;
      if (engine == 'on_device') {
        ocrText = _input?.ocrText;
        if (ocrText == null) {
          final result = await ref
              .read(prescriptionTextReaderProvider)
              .readImage(widget.input.imagePath);
          ocrText = result.text;
          _input = widget.input.withOcrText(ocrText);
        }
      }

      if (_prescriptionId == null) {
        setState(() => _stage = _Stage.uploading);
        final prescription = await repository.upload(
          widget.memberId,
          imagePath: widget.input.imagePath,
          creationId: widget.input.creationId,
        );
        _prescriptionId = prescription.id;
      }

      setState(() => _stage = _Stage.extracting);
      final result = await repository.extract(
        _prescriptionId!,
        engine: engine,
        ocrText: engine == 'on_device' ? ocrText : null,
        cloudConsent: cloudConsent,
      );
      if (!mounted) return;
      if (result.extractions.isEmpty) {
        setState(() => _failure = _Failure.nothingFound);
        return;
      }
      deleteTemporaryImage(widget.input.imagePath);
      context.pushReplacement('/prescriptions/${result.id}/review');
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() => _failure = _mapError(error));
    } on Object {
      // The on-device reader failed before any upload.
      if (!mounted) return;
      setState(() => _failure = _Failure.extractionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  _Failure _mapError(ApiError error) {
    if (error.code == 'NETWORK_ERROR') return _Failure.offline;
    if (error.code == 'EXTRACTION_RATE_LIMITED') return _Failure.rateLimited;
    if (error.code == 'EXTRACTION_FAILED') return _Failure.extractionFailed;
    const imageCodes = {
      'IMAGE_TOO_LARGE',
      'IMAGE_UNSUPPORTED_TYPE',
      'IMAGE_UNREADABLE',
      'IMAGE_EMPTY',
      'IMAGE_TOO_LARGE_DIMENSIONS',
      'CREATION_ID_CONFLICT',
    };
    if (_stage == _Stage.uploading ||
        imageCodes.contains(error.code) ||
        error.statusCode == 413) {
      return _Failure.uploadFailed;
    }
    return _Failure.extractionFailed;
  }

  Future<void> _readWithCloud() async {
    if (_busy) return;
    final agreed = await confirmCloudExtraction(context);
    if (!agreed || !mounted) return;
    await _run(engine: 'cloud', cloudConsent: true);
  }

  void _addManually() {
    deleteTemporaryImage(widget.input.imagePath);
    context.go('/family/${widget.memberId}/medications/new');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.rxProcessingTitle)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: _failure == null ? _progress(l10n) : _failureView(l10n),
          ),
        ),
      ),
    );
  }

  Widget _progress(AppLocalizations l10n) {
    final label = switch (_stage) {
      _Stage.reading => l10n.rxProcessingReading,
      _Stage.uploading => l10n.rxProcessingUploading,
      _Stage.extracting => l10n.rxProcessingExtracting,
    };
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          Text(
            label,
            key: const Key('processingStage'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.rxProcessingNoneAdded,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: FamilyMedColors.textSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _failureView(AppLocalizations l10n) {
    final (title, body) = switch (_failure!) {
      _Failure.offline => (l10n.rxFailureOfflineTitle, l10n.rxFailureOfflineBody),
      _Failure.uploadFailed => (l10n.rxFailureUploadTitle, l10n.rxFailureUploadBody),
      _Failure.extractionFailed => (
          l10n.rxFailureExtractTitle,
          l10n.rxFailureExtractBody,
        ),
      _Failure.rateLimited => (l10n.rxFailureRateLimitTitle, l10n.rxFailureRateLimitBody),
      _Failure.nothingFound => (l10n.rxNothingFoundTitle, l10n.rxNothingFoundBody),
    };
    final offerCloud = _cloudAvailable &&
        (_failure == _Failure.extractionFailed || _failure == _Failure.nothingFound);

    return ListView(
      children: [
        FamilyMedSoftCard(
          key: const Key('processingFailure'),
          color: FamilyMedColors.warningSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(body, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('processingRetry'),
          onPressed: _busy
              ? null
              : () => _run(
                    engine: _lastEngine,
                    cloudConsent: _lastEngine == 'cloud',
                  ),
          child: Text(l10n.retry),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          key: const Key('processingAddManually'),
          onPressed: _busy ? null : _addManually,
          child: Text(l10n.addManually),
        ),
        if (offerCloud) ...[
          const SizedBox(height: 20),
          FamilyMedSoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.rxCloudOfferBody, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 10),
                OutlinedButton(
                  key: const Key('readWithCloud'),
                  onPressed: _busy ? null : _readWithCloud,
                  child: Text(l10n.rxReadWithCloud),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
