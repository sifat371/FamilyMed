import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/prescriptions/presentation/cloud_consent_sheet.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_errors.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _Stage { reading, uploading, extracting }

enum _Failure {
  offline,
  uploadFailed,
  extractionFailed,
  rateLimited,
  nothingFound,
  inProgress,
  alreadyResolved,
  creationConflict,
}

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
  String? _detail;
  bool _busy = false;
  bool _cloudAvailable = false;
  bool _refreshing = false;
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
      _detail = null;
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
      await _finishTo('/prescriptions/${result.id}/review', replace: true);
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = _mapError(error);
        _detail = prescriptionErrorMessage(AppLocalizations.of(context), error);
      });
    } on Object {
      // The on-device reader failed before any upload.
      if (!mounted) return;
      setState(() => _failure = _Failure.extractionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  _Failure _mapError(ApiError error) {
    switch (error.code) {
      case 'NETWORK_ERROR':
        return _Failure.offline;
      case 'EXTRACTION_RATE_LIMITED':
        return _Failure.rateLimited;
      case 'EXTRACTION_FAILED':
        return _Failure.extractionFailed;
      case 'EXTRACTION_IN_PROGRESS':
        return _Failure.inProgress;
      case 'EXTRACTION_ALREADY_RESOLVED':
        return _Failure.alreadyResolved;
      case 'CREATION_ID_CONFLICT':
        return _Failure.creationConflict;
    }
    const imageCodes = {
      'IMAGE_TOO_LARGE',
      'IMAGE_TOO_LARGE_DIMENSIONS',
      'IMAGE_UNSUPPORTED_TYPE',
      'IMAGE_UNREADABLE',
      'IMAGE_EMPTY',
    };
    if (_stage == _Stage.uploading ||
        imageCodes.contains(error.code) ||
        error.statusCode == 413) {
      return _Failure.uploadFailed;
    }
    return _Failure.extractionFailed;
  }

  /// Re-reads the prescription. Never uploads or runs an extraction, so a paid cloud read is not repeated.
  Future<void> _refresh() async {
    final id = _prescriptionId;
    if (id == null || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      final current = await ref
          .read(prescriptionRepositoryProvider)
          .getPrescription(id);
      if (!mounted) return;
      if (current.extractions.isNotEmpty) {
        await _finishTo('/prescriptions/${current.id}/review', replace: true);
      } else {
        setState(() => _failure = _Failure.nothingFound);
      }
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = _mapError(error);
        _detail = prescriptionErrorMessage(AppLocalizations.of(context), error);
      });
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _finishTo(String location, {required bool replace}) async {
    await ref
        .read(prescriptionTempStoreProvider)
        .delete(widget.input.imagePath);
    if (!mounted) return;
    if (replace) {
      context.pushReplacement(location);
    } else {
      context.push(location);
    }
  }

  Future<void> _readWithCloud() async {
    if (_busy) return;
    final agreed = await confirmCloudExtraction(context);
    if (!agreed || !mounted) return;
    await _run(engine: 'cloud', cloudConsent: true);
  }

  Future<void> _addManually() async {
    await ref
        .read(prescriptionTempStoreProvider)
        .delete(widget.input.imagePath);
    if (!mounted) return;
    context.go('/family/${widget.memberId}/medications/new');
  }

  void _startNewScan() {
    context.go('/family/${widget.memberId}/prescriptions/new');
  }

  /// Opens the reviewed prescription again. The review screen reloads the current server state.
  void _showCurrentState() {
    final id = _prescriptionId;
    if (id == null) return;
    ref.invalidate(prescriptionDetailProvider(id));
    context.pushReplacement('/prescriptions/$id/review');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref
              .read(prescriptionTempStoreProvider)
              .delete(widget.input.imagePath);
        }
      },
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
    final failure = _failure!;
    final (title, body) = switch (failure) {
      _Failure.offline => (
        l10n.rxFailureOfflineTitle,
        l10n.rxFailureOfflineBody,
      ),
      _Failure.uploadFailed => (
        l10n.rxFailureUploadTitle,
        l10n.rxFailureUploadBody,
      ),
      _Failure.extractionFailed => (
        l10n.rxFailureExtractTitle,
        l10n.rxFailureExtractBody,
      ),
      _Failure.rateLimited => (
        l10n.rxFailureRateLimitTitle,
        l10n.rxFailureRateLimitBody,
      ),
      _Failure.nothingFound => (
        l10n.rxNothingFoundTitle,
        l10n.rxNothingFoundBody,
      ),
      _Failure.inProgress => (l10n.rxStillReading, l10n.rxErrorInProgress),
      _Failure.alreadyResolved => (
        l10n.rxErrorAlreadyResolved,
        l10n.rxErrorAlreadyResolved,
      ),
      _Failure.creationConflict => (
        l10n.rxFailureUploadTitle,
        l10n.rxErrorCreationConflict,
      ),
    };
    // Friendly text from the error code only, never raw server text.
    final detail = _detail;
    final offerCloud =
        _cloudAvailable &&
        (failure == _Failure.extractionFailed ||
            failure == _Failure.nothingFound);

    final actions = <Widget>[];
    switch (failure) {
      case _Failure.inProgress:
        actions.add(
          FilledButton(
            key: const Key('processingRefresh'),
            onPressed: _refreshing ? null : _refresh,
            child: _refreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.rxRefresh),
          ),
        );
        actions.add(const SizedBox(height: 10));
        actions.add(
          OutlinedButton(
            key: const Key('processingAddManually'),
            onPressed: _busy ? null : _addManually,
            child: Text(l10n.addManually),
          ),
        );
      case _Failure.alreadyResolved:
        actions.add(
          FilledButton(
            key: const Key('processingShowCurrent'),
            onPressed: _showCurrentState,
            child: Text(l10n.rxResumeReview),
          ),
        );
      case _Failure.creationConflict:
        // No Retry: the same photo cannot be sent again with different details.
        actions.add(
          FilledButton(
            key: const Key('processingNewScan'),
            onPressed: _startNewScan,
            child: Text(l10n.rxStartNewScan),
          ),
        );
      default:
        actions.add(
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
        );
        actions.add(const SizedBox(height: 10));
        actions.add(
          OutlinedButton(
            key: const Key('processingAddManually'),
            onPressed: _busy ? null : _addManually,
            child: Text(l10n.addManually),
          ),
        );
    }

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
              if (detail != null) ...[
                const SizedBox(height: 8),
                Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        ...actions,
        if (offerCloud) ...[
          const SizedBox(height: 20),
          FamilyMedSoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.rxCloudOfferBody,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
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
