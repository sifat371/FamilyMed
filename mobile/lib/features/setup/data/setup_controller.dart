import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/schedules/data/notification_preference_repository.dart';
import 'package:familymed/features/schedules/data/plan_saver.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/setup/domain/setup_line.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// The person the medicines are for: known already, or described just enough
/// to create them when the first photo or name arrives.
@immutable
class SetupPerson {
  const SetupPerson.known(FamilyMember this.member)
    : relationship = '',
      name = '',
      timezone = '';

  const SetupPerson.newOne({
    required this.relationship,
    required this.name,
    this.timezone = defaultTimezone,
  }) : member = null;

  static const defaultTimezone = 'Asia/Dhaka';

  final FamilyMember? member;
  final String relationship;
  final String name;
  final String timezone;

  bool get isReady => member != null || name.trim().isNotEmpty;
}

enum ReadProblem { offline, unread, busy, failed }

@immutable
class SetupState {
  const SetupState({
    this.person,
    this.prescriptionId,
    this.lines = const [],
    this.existing = const [],
    this.reading = false,
    this.readProblem,
    this.saving = false,
    this.saveFailed = false,
  });

  final SetupPerson? person;
  final String? prescriptionId;
  final List<SetupLine> lines;

  /// The person's medicines before this setup, to notice a repeat.
  final List<MemberMedication> existing;
  final bool reading;
  final ReadProblem? readProblem;
  final bool saving;
  final bool saveFailed;

  SetupQuestion? questionAt(int index) => lines[index].question(
    existing: existing,
    before: lines.sublist(0, index),
  );

  int get openQuestions => [
    for (var i = 0; i < lines.length; i++)
      if (questionAt(i) != null) i,
  ].length;

  bool get canStart => lines.isNotEmpty && openQuestions == 0 && !saving;

  SetupState copyWith({
    SetupPerson? person,
    String? prescriptionId,
    List<SetupLine>? lines,
    List<MemberMedication>? existing,
    bool? reading,
    ReadProblem? readProblem,
    bool clearProblem = false,
    bool? saving,
    bool? saveFailed,
  }) => SetupState(
    person: person ?? this.person,
    prescriptionId: prescriptionId ?? this.prescriptionId,
    lines: lines ?? this.lines,
    existing: existing ?? this.existing,
    reading: reading ?? this.reading,
    readProblem: clearProblem ? null : readProblem ?? this.readProblem,
    saving: saving ?? this.saving,
    saveFailed: saveFailed ?? this.saveFailed,
  );
}

/// From a photo or a typed name to running reminders. Reading and saving are
/// automatic; deciding is not. Nothing reaches the medicine list before
/// [start], which the user presses after checking every line.
class SetupController extends StateNotifier<SetupState> {
  SetupController(
    this._ref, {
    DateTime Function()? now,
    this.pollDelay = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now,
       _photos = _ref.read(prescriptionTempStoreProvider),
       super(const SetupState());

  final Ref _ref;
  final DateTime Function() _now;

  /// Kept, because the photo is deleted while the provider is going away.
  final PrescriptionTempStore _photos;
  final Duration pollDelay;

  /// Counts setups, so a slow reply never lands in a newer one.
  int _visit = 0;

  String? _photoPath;

  /// The photo being read, to show it meanwhile.
  String? get photoPath => _photoPath;
  String _photoId = '';
  String? _ocrText;

  /// Lines taken off the list, to tell the server they were not medicines.
  final List<PrescriptionExtraction> _rejected = [];

  PrescriptionRepository get _prescriptions =>
      _ref.read(prescriptionRepositoryProvider);

  // ---- who ----

  /// A new setup. Anything unfinished stays with its prescription.
  void begin({SetupPerson? person}) {
    _visit++;
    _dropPhoto();
    _rejected.clear();
    state = SetupState(person: person);
  }

  void choosePerson(SetupPerson person) =>
      state = state.copyWith(person: person);

  Future<FamilyMember> _ensureMember() async {
    final person = state.person!;
    final known = person.member;
    if (known != null) return known;
    final family = _ref.read(familyRepositoryProvider);
    // An earlier try may have reached the server although its reply was lost.
    final current = await family.listMembers();
    final name = person.name.trim();
    var member = current
        .where(
          (item) =>
              item.relationship == person.relationship && item.name == name,
        )
        .firstOrNull;
    member ??= await family.createMember(
      name: name,
      relationship: person.relationship,
      preferredLanguage:
          _ref.read(authControllerProvider).user?.preferredLanguage ?? 'bn',
      timezone: person.timezone,
    );
    _ref.invalidate(familyMembersProvider);
    if (mounted && identical(state.person, person)) {
      choosePerson(SetupPerson.known(member));
    }
    return member;
  }

  Future<void> _loadExisting(String memberId) async {
    try {
      final existing = await _ref
          .read(medicationRepositoryProvider)
          .listMedications(memberId);
      if (mounted) state = state.copyWith(existing: existing);
    } on ApiError {
      // The repeat check is a courtesy; saving reports its own problems.
    }
  }

  DateTime _today(String timezone) => localDayInTimezone(_now(), timezone);

  // ---- reading ----

  /// Reads a new photo. True when there are lines to check.
  ///
  /// [askCloud] is awaited while the photo is shown. True means the user agreed
  /// to have this photo read by the cloud AI, which also reads handwriting.
  Future<bool> readPhoto(
    String path, {
    Future<bool> Function()? askCloud,
  }) async {
    if (state.reading) return false;
    _visit++;
    _dropPhoto();
    _photoId = const Uuid().v4();
    state = SetupState(person: state.person, reading: true);
    final visit = _visit;
    try {
      final kept = await _photos.adopt(path, _photoId);
      if (!mounted || visit != _visit) {
        _photos.delete(kept).ignore();
        return false;
      }
      _photoPath = kept;
      // Show the photo itself while it is read.
      state = state.copyWith();
    } on Object {
      if (mounted && visit == _visit) _fail(ReadProblem.failed);
      return false;
    }
    final withCloud = await askCloud?.call() ?? false;
    if (!mounted || visit != _visit) return false;
    return _read(withCloud: withCloud);
  }

  Future<bool> readAgain({bool withCloud = false}) async {
    if (state.reading || _photoPath == null) return false;
    state = state.copyWith(reading: true, clearProblem: true);
    return _read(withCloud: withCloud);
  }

  Future<bool> _read({bool withCloud = false}) async {
    final visit = _visit;
    bool current() => mounted && visit == _visit;
    try {
      final member = await _ensureMember();
      if (!current()) return false;
      if (!withCloud) {
        await _readOnPhone();
        if (!current()) return false;
      }
      var id = state.prescriptionId;
      if (id == null) {
        id = (await _upload(member.id)).id;
        if (!current()) return false;
        state = state.copyWith(prescriptionId: id);
      }
      Prescription prescription;
      try {
        prescription = await _extract(id, withCloud ? null : _ocrText);
      } on ApiError catch (error) {
        // The cloud could not read it. The phone may still find printed names.
        if (!withCloud || !_cloudRefused.contains(error.code)) rethrow;
        if (!current()) return false;
        await _readOnPhone();
        if (!current()) return false;
        prescription = await _extract(id, _ocrText);
      }
      if (!current()) return false;
      if (prescription.extractions.isEmpty) {
        _fail(ReadProblem.unread);
        return false;
      }
      await _openPrescription(prescription, member, visit);
      if (!current()) return false;
      _dropPhoto();
      return true;
    } on ApiError catch (error) {
      if (current()) {
        _fail(switch (error.code) {
          'NETWORK_ERROR' => ReadProblem.offline,
          'EXTRACTION_RATE_LIMITED' => ReadProblem.busy,
          'EXTRACTION_FAILED' || 'IMAGE_UNREADABLE' => ReadProblem.unread,
          _ => ReadProblem.failed,
        });
      }
    } on Object {
      // The reader on the phone itself failed.
      if (current()) _fail(ReadProblem.unread);
    }
    return false;
  }

  static const _cloudRefused = {
    'EXTRACTION_FAILED',
    'EXTRACTION_RATE_LIMITED',
    'CLOUD_EXTRACTION_UNAVAILABLE',
  };

  Future<void> _readOnPhone() async {
    final visit = _visit;
    if (_ocrText != null) return;
    final result = await _ref
        .read(prescriptionTextReaderProvider)
        .readImage(_photoPath!);
    if (visit == _visit) _ocrText = result.text;
  }

  Future<Prescription> _upload(String memberId) async {
    try {
      return await _prescriptions.upload(
        memberId,
        imagePath: _photoPath!,
        creationId: _photoId,
      );
    } on ApiError catch (error) {
      if (error.code != 'CREATION_ID_CONFLICT') rethrow;
      // The same number was used for another person's photo: take a new one.
      _photoId = const Uuid().v4();
      return _prescriptions.upload(
        memberId,
        imagePath: _photoPath!,
        creationId: _photoId,
      );
    }
  }

  Future<Prescription> _extract(String id, String? text) async {
    Prescription result;
    try {
      result = await _prescriptions.extract(
        id,
        engine: text == null ? 'cloud' : 'on_device',
        ocrText: text,
        cloudConsent: text == null,
      );
    } on ApiError catch (error) {
      if (error.code != 'EXTRACTION_ALREADY_RESOLVED' &&
          error.code != 'EXTRACTION_IN_PROGRESS') {
        rethrow;
      }
      // An earlier request is still at work. Wait for it, never repeat it.
      result = await _prescriptions.getPrescription(id);
    }
    // The photo stands in line on the server. Leaving this page is fine: Home
    // shows it when it is ready.
    final visit = _visit;
    var lost = 0;
    while (result.isBeingRead) {
      await Future<void>.delayed(pollDelay);
      if (!mounted || visit != _visit) return result;
      try {
        result = await _prescriptions.getPrescription(id);
        lost = 0;
      } on ApiError {
        // A short gap in the connection must not throw the reading away.
        if (++lost > 15) rethrow;
      }
    }
    if (result.status == 'failed') {
      throw const ApiError(
        code: 'EXTRACTION_FAILED',
        message: 'The photo could not be read.',
      );
    }
    return result;
  }

  void _fail(ReadProblem problem) =>
      state = state.copyWith(reading: false, readProblem: problem);

  /// Continues a prescription that was read but not finished.
  Future<void> resume(String prescriptionId) async {
    begin();
    final visit = _visit;
    final prescription = await _prescriptions.getPrescription(prescriptionId);
    final member = await _ref
        .read(familyRepositoryProvider)
        .getMember(prescription.familyMemberId);
    await _openPrescription(prescription, member, visit);
  }

  Future<void> _openPrescription(
    Prescription prescription,
    FamilyMember member,
    int visit,
  ) async {
    if (!mounted || visit != _visit) return;
    await _loadExisting(member.id);
    if (!mounted || visit != _visit) return;
    final drafts = {
      for (final item in state.existing)
        if (item.status == 'draft') item.id,
    };
    final today = _today(member.timezone);
    final extractions = [...prescription.extractions]
      ..sort((a, b) => a.position.compareTo(b.position));
    // The reader on the phone does not know steps, so it never makes any.
    final starts = prescription.engine == 'cloud'
        ? stepStarts(
            extractions,
            today: today,
            endOf: (step) => state.existing
                .where((item) => item.id == step.memberMedicationId)
                .firstOrNull
                ?.endDate,
          )
        : const <String, DateTime>{};
    state = SetupState(
      person: SetupPerson.known(member),
      prescriptionId: prescription.id,
      existing: state.existing,
      lines: [
        for (final extraction in extractions)
          if (extraction.isPending ||
              drafts.contains(extraction.memberMedicationId))
            SetupLine.fromExtraction(
              extraction,
              // The same for every visit, even after the app was closed.
              creationId: const Uuid().v5(
                Namespace.url.value,
                'familymed:extraction:${extraction.id}',
              ),
              today: today,
              startDate: starts[extraction.id],
            ),
      ],
    );
  }

  void _dropPhoto() {
    final path = _photoPath;
    _photoPath = null;
    _ocrText = null;
    if (path != null) {
      _photos.delete(path).ignore();
    }
  }

  // ---- checking ----

  /// A medicine typed by the user. Times are never guessed for it.
  Future<bool> addTyped(String name, {String? strength, String? form}) async {
    final FamilyMember member;
    try {
      member = await _ensureMember();
    } on ApiError {
      return false;
    }
    if (!mounted) return false;
    if (state.existing.isEmpty) await _loadExisting(member.id);
    if (!mounted) return false;
    state = state.copyWith(
      clearProblem: true,
      lines: [
        ...state.lines,
        SetupLine(
          creationId: const Uuid().v4(),
          plan: MedicinePlan(
            name: name.trim(),
            strength: strength,
            form: form,
            startDate: _today(member.timezone),
          ),
        ),
      ],
    );
    return true;
  }

  void _replace(String creationId, SetupLine Function(SetupLine line) change) {
    state = state.copyWith(
      lines: [
        for (final line in state.lines)
          line.creationId == creationId ? change(line) : line,
      ],
    );
  }

  void setPlan(String creationId, MedicinePlan plan) =>
      _replace(creationId, (line) => line.copyWith(plan: plan));

  void setName(
    String creationId,
    String name, {
    String? strength,
    String? form,
    String? candidateId,
  }) => _replace(
    creationId,
    (line) => line.copyWith(
      plan: line.plan.renamed(name.trim(), strength: strength, form: form),
      candidateId: candidateId,
      nameSettled: true,
      duplicateSettled: false,
    ),
  );

  void keepDuplicate(String creationId) =>
      _replace(creationId, (line) => line.copyWith(duplicateSettled: true));

  void remove(String creationId) {
    final line = state.lines.firstWhere((l) => l.creationId == creationId);
    final extraction = line.extraction;
    if (extraction != null && extraction.isPending) _rejected.add(extraction);
    state = state.copyWith(
      lines: state.lines.where((l) => l.creationId != creationId).toList(),
    );
  }

  // ---- saving ----

  /// Saves every line and turns reminders on. After an interruption it can be
  /// pressed again: finished steps are recognised, not repeated.
  Future<bool> start() async {
    if (!state.canStart) return false;
    state = state.copyWith(saving: true, saveFailed: false);
    final member = state.person!.member!;
    final saver = _ref.read(planSaverProvider);
    try {
      for (final line in state.lines) {
        final saved = await _saveMedicine(member.id, line);
        if (!mounted) return false;
        _replace(line.creationId, (l) => l.copyWith(medicationId: saved.id));
        await saver.save(saved, line.plan, timezone: member.timezone);
      }
      for (final extraction in _rejected) {
        try {
          await _prescriptions.reject(extraction.id);
        } on ApiError {
          // It stays with the prescription as undecided; nothing is taken.
        }
      }
      await _ref
          .read(notificationPreferenceRepositoryProvider)
          .updatePreference(member.id, enabled: true);
    } on Object {
      if (mounted) state = state.copyWith(saving: false, saveFailed: true);
      return false;
    }
    try {
      await _ref.read(notificationSchedulerProvider).requestPermission();
    } on Object {
      // Home says so when the phone blocks reminders.
    }
    _ref.invalidate(reminderStatusProvider);
    await saver.refresh(member.id);
    return true;
  }

  Future<MemberMedication> _saveMedicine(
    String memberId,
    SetupLine line,
  ) async {
    final medications = _ref.read(medicationRepositoryProvider);
    final known = line.medicationId;
    if (known != null) return medications.getMedication(known);
    final plan = line.plan;
    final extraction = line.extraction;
    if (extraction == null) {
      try {
        return await medications.createMedication(
          memberId,
          displayName: plan.name.trim(),
          strength: plan.strength,
          dosageForm: plan.form,
          startDate: plan.startDate,
          endDate: plan.endDate,
          creationId: line.creationId,
        );
      } on ApiError catch (error) {
        if (error.statusCode != 409) rethrow;
        // Saved by an earlier try, before the user changed something.
        return await medications.getMedication(line.creationId);
      }
    }
    final candidate = line.candidateId;
    if (candidate != null) {
      try {
        await _prescriptions.selectCandidate(
          extraction.id,
          candidateId: candidate,
        );
      } on ApiError catch (error) {
        // Only a link to the medicine list. The name itself follows below.
        if (error.code == 'NETWORK_ERROR') rethrow;
      }
    }
    try {
      final confirmed = await _prescriptions.confirm(
        extraction.id,
        creationId: line.creationId,
        displayName: plan.name.trim(),
        strength: plan.strength,
        dosageForm: plan.form,
        startDate: plan.startDate,
        endDate: plan.endDate,
      );
      return await medications.getMedication(confirmed.medicationId);
    } on ApiError catch (error) {
      if (error.statusCode != 409) rethrow;
      final current = await _prescriptions.getPrescription(
        extraction.prescriptionId,
      );
      final id = current.extractions
          .where((item) => item.id == extraction.id)
          .firstOrNull
          ?.memberMedicationId;
      if (id == null) rethrow;
      return medications.getMedication(id);
    }
  }

  @override
  void dispose() {
    _dropPhoto();
    super.dispose();
  }
}

final setupProvider = StateNotifierProvider<SetupController, SetupState>((ref) {
  // Another account must never see this one's unfinished setup.
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return SetupController(ref);
});
