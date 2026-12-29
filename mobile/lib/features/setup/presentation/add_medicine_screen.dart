import 'dart:async';
import 'dart:io';

import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/medications/presentation/medicine_name_sheet.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/presentation/cloud_consent_sheet.dart';
import 'package:familymed/features/setup/data/setup_controller.dart';
import 'package:familymed/features/setup/presentation/person_chooser.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// A photo taken just before Android closed the app, handed over at start-up.
final lostPhotoProvider = StateProvider<String?>((ref) => null);

/// Photograph a prescription, or type a name.
class AddMedicineScreen extends ConsumerStatefulWidget {
  const AddMedicineScreen({super.key, this.memberId});

  final String? memberId;

  @override
  ConsumerState<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends ConsumerState<AddMedicineScreen> {
  bool _picking = false;
  bool _asking = false;
  bool _whoMissing = false;
  String? _error;

  /// Waits here until we know who it is for.
  String? _keptPhoto;

  @override
  void initState() {
    super.initState();
    _keptPhoto = ref.read(lostPhotoProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  Future<void> _begin() async {
    if (!mounted) return;
    ref.read(lostPhotoProvider.notifier).state = null;
    ref.read(setupProvider.notifier).begin();
    final id = widget.memberId;
    if (id == null) return;
    try {
      final member = await ref.read(familyMemberProvider(id).future);
      if (!mounted) return;
      ref.read(setupProvider.notifier).choosePerson(SetupPerson.known(member));
    } on Object {
      // The chips are there to choose from.
    }
  }

  bool _whoIsKnown() {
    final known = ref.read(setupProvider).person?.isReady ?? false;
    setState(() => _whoMissing = !known);
    return known;
  }

  Future<void> _photo(Future<String?> Function() source) async {
    if (_picking || !_whoIsKnown()) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final path = await source();
      if (path == null || !mounted) return;
      _keptPhoto = null;
      unawaited(_read(path));
    } on PrescriptionPickException catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error.failure) {
            PickFailure.cameraPermission => l10n.rxCameraPermissionDenied,
            PickFailure.cameraUnavailable => l10n.rxCameraUnavailable,
            PickFailure.galleryUnavailable => l10n.rxPickFailed,
          },
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _read(String path) async {
    final found = await ref
        .read(setupProvider.notifier)
        .readPhoto(path, askCloud: _askCloud);
    if (found && mounted) unawaited(context.push('/add/check'));
  }

  /// The cloud AI reads handwriting and Bangla, which the phone cannot. It is
  /// offered first, and this photo is sent only after a yes.
  Future<bool> _askCloud() async {
    var able = await ref.read(scanCapabilitiesProvider.future);
    if (identical(able, ScanCapabilities.unavailable)) {
      // No answer, which is not a no: the server may have been waking up.
      if (!mounted) return false;
      able = await ref.refresh(scanCapabilitiesProvider.future);
    }
    if (!able.cloudExtraction || !mounted) return false;
    setState(() => _asking = true);
    final agreed = await confirmCloudExtraction(context, phoneInstead: true);
    if (mounted) setState(() => _asking = false);
    return agreed;
  }

  Future<void> _again({bool withCloud = false}) async {
    if (withCloud && !await confirmCloudExtraction(context)) return;
    if (!mounted) return;
    final found = await ref
        .read(setupProvider.notifier)
        .readAgain(withCloud: withCloud);
    if (found && mounted) unawaited(context.push('/add/check'));
  }

  Future<void> _type() async {
    if (!_whoIsKnown()) return;
    final picked = await pickMedicineName(context);
    if (picked == null || !mounted) return;
    final added = await ref
        .read(setupProvider.notifier)
        .addTyped(picked.name, strength: picked.strength, form: picked.form);
    if (!mounted) return;
    if (added) {
      unawaited(context.push('/add/check'));
    } else {
      setState(() => _error = AppLocalizations.of(context).networkError);
    }
  }

  void _close() => context.canPop() ? context.pop() : context.go('/today');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final setup = ref.watch(setupProvider);
    // Asked early, so a sleeping server is awake when the photo is ready.
    ref.watch(scanCapabilitiesProvider);
    final problem = setup.readProblem;
    final picker = ref.read(prescriptionImagePickerProvider);
    final photo = ref.read(setupProvider.notifier).photoPath ?? _keptPhoto;

    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('closeAdd'),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _close,
            icon: const Icon(Icons.arrow_back),
          ),
          title: FittedBox(fit: BoxFit.scaleDown, child: Text(l10n.photoTitle)),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 16),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!setup.reading && problem == null) ...[
                        PersonChooser(missing: _whoMissing),
                        const SizedBox(height: 16),
                      ],
                      Expanded(
                        child: _PhotoFrame(
                          path: photo,
                          reading: setup.reading && !_asking,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (setup.reading)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 40, top: 6),
                          child: Column(
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  l10n.readingPhoto,
                                  key: const Key('readingPhoto'),
                                  textAlign: TextAlign.center,
                                  style: text.titleLarge,
                                ),
                              ),
                              // The phone's own reading ends when one leaves.
                              if (setup.prescriptionId != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  l10n.readingCanLeave,
                                  key: const Key('readingCanLeave'),
                                  textAlign: TextAlign.center,
                                  style: text.bodyMedium,
                                ),
                              ],
                            ],
                          ),
                        )
                      else if (problem != null)
                        _ReadProblem(
                          problem: problem,
                          onAgain: _again,
                          onCloud: () => _again(withCloud: true),
                          onRetake: () => _photo(picker.capture),
                          onType: _type,
                        )
                      else ...[
                        Text(
                          l10n.photoHint,
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            key: const Key('addError'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        if (_keptPhoto case final kept?)
                          FilledButton(
                            key: const Key('useKeptPhoto'),
                            onPressed: _picking
                                ? null
                                : () => _photo(() async => kept),
                            child: Text(l10n.continueLabel),
                          )
                        else
                          FilledButton.icon(
                            key: const Key('takePhoto'),
                            onPressed: _picking
                                ? null
                                : () => _photo(picker.capture),
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: Text(l10n.takePhoto),
                          ),
                        const SizedBox(height: 6),
                        ButtonPair(
                          TextButton(
                            key: const Key('choosePhoto'),
                            onPressed: _picking
                                ? null
                                : () => _photo(picker.pickFromGallery),
                            child: Text(l10n.choosePhoto),
                          ),
                          TextButton(
                            key: const Key('typeName'),
                            onPressed: _type,
                            child: Text(l10n.typeName),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadProblem extends ConsumerWidget {
  const _ReadProblem({
    required this.problem,
    required this.onAgain,
    required this.onCloud,
    required this.onRetake,
    required this.onType,
  });

  final ReadProblem problem;
  final VoidCallback onAgain;
  final VoidCallback onCloud;
  final VoidCallback onRetake;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final (title, body) = switch (problem) {
      ReadProblem.offline => (l10n.photoOfflineTitle, l10n.photoOfflineBody),
      ReadProblem.unread => (l10n.photoUnreadTitle, l10n.photoUnreadBody),
      ReadProblem.busy => (l10n.photoBusyTitle, l10n.photoBusyBody),
      ReadProblem.failed => (l10n.photoFailedTitle, l10n.photoFailedBody),
    };
    final cloud =
        problem == ReadProblem.unread &&
        (ref.watch(scanCapabilitiesProvider).valueOrNull?.cloudExtraction ??
            false);
    // The same photo gives the same answer, so a retry is not offered.
    final typeFirst = problem == ReadProblem.unread && !cloud;
    return Column(
      key: const Key('readProblem'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, textAlign: TextAlign.center, style: text.titleLarge),
        const SizedBox(height: 6),
        Text(body, textAlign: TextAlign.center, style: text.bodyMedium),
        const SizedBox(height: 14),
        if (cloud) ...[
          FilledButton(
            key: const Key('readWithCloud'),
            onPressed: onCloud,
            child: Text(l10n.rxReadWithCloud),
          ),
          const SizedBox(height: 6),
        ] else
          FilledButton(
            key: Key(typeFirst ? 'typeName' : 'readAgain'),
            onPressed: typeFirst ? onType : onAgain,
            child: Text(typeFirst ? l10n.typeName : l10n.retry),
          ),
        const SizedBox(height: 6),
        if (typeFirst)
          TextButton(
            key: const Key('retake'),
            onPressed: onRetake,
            child: Text(l10n.takeAgain),
          )
        else
          ButtonPair(
            TextButton(
              key: const Key('retake'),
              onPressed: onRetake,
              child: Text(l10n.takeAgain),
            ),
            TextButton(
              key: const Key('typeName'),
              onPressed: onType,
              child: Text(l10n.typeName),
            ),
          ),
      ],
    );
  }
}

/// The photo while it is read; before that, a drawn example of how to hold it.
class _PhotoFrame extends StatefulWidget {
  const _PhotoFrame({required this.path, required this.reading});

  final String? path;
  final bool reading;

  @override
  State<_PhotoFrame> createState() => _PhotoFrameState();
}

class _PhotoFrameState extends State<_PhotoFrame>
    with SingleTickerProviderStateMixin {
  late final _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _move();
  }

  @override
  void didUpdateWidget(_PhotoFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    _move();
  }

  void _move() {
    if (widget.reading && !MediaQuery.disableAnimationsOf(context)) {
      if (!_light.isAnimating) _light.repeat(reverse: true);
    } else {
      _light.stop();
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 200),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF14110E),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (path == null)
              const Center(child: _DrawnPaper())
            else
              Image.file(
                File(path),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Center(child: _DrawnPaper()),
              ),
            if (widget.reading)
              AnimatedBuilder(
                animation: _light,
                builder: (context, child) => Align(
                  alignment: Alignment(0, _light.value * 2 - 1),
                  child: child,
                ),
                child: Container(
                  height: 70,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00FFBE8A), Color(0x88FF8A66)],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DrawnPaper extends StatelessWidget {
  const _DrawnPaper();

  @override
  Widget build(BuildContext context) {
    Widget line(double width, {Color color = const Color(0xFF22316F)}) =>
        Container(
          width: width,
          height: 5,
          margin: const EdgeInsets.only(bottom: 11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(3),
          ),
        );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Transform.rotate(
          angle: -.035,
          child: Container(
            width: 210,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
            decoration: BoxDecoration(
              color: const Color(0xFFFBFAF4),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(96, color: FamilyMedColors.textSecondary),
                line(130, color: FamilyMedColors.textSecondary),
                const Divider(height: 14),
                line(150),
                line(120),
                line(164),
                line(70),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
