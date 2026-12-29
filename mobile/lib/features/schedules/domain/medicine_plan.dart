import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';

class PlanTime {
  const PlanTime(this.localTime, {required this.quantity, required this.unit});

  /// HH:mm on the clock where the person lives.
  final String localTime;
  final String quantity;
  final String unit;

  PlanTime copyWith({String? quantity, String? unit}) => PlanTime(
    localTime,
    quantity: quantity ?? this.quantity,
    unit: unit ?? this.unit,
  );

  @override
  bool operator ==(Object other) =>
      other is PlanTime &&
      other.localTime == localTime &&
      other.quantity == quantity &&
      other.unit == unit;

  @override
  int get hashCode => Object.hash(localTime, quantity, unit);
}

/// Everything a person decides about one medicine, on one small sheet.
class MedicinePlan {
  const MedicinePlan({
    required this.name,
    this.strength,
    this.form,
    this.times = const [],
    this.meal = 'unspecified',
    this.repeat = const ScheduleRepeat(),
    required this.startDate,
    this.endDate,
    this.rawInstruction,
  });

  /// The server accepts no more.
  static const maxTimes = 8;

  final String name;
  final String? strength;
  final String? form;

  /// Always in clock order.
  final List<PlanTime> times;
  final String meal;
  final ScheduleRepeat repeat;
  final DateTime startDate;
  final DateTime? endDate;

  /// What the prescription says, kept word for word.
  final String? rawInstruction;

  factory MedicinePlan.fromSaved(
    MemberMedication medication,
    MedicationSchedule? schedule,
  ) => MedicinePlan(
    name: medication.displayName,
    strength: medication.strength,
    form: medication.dosageForm,
    times: _sorted([
      for (final time in schedule?.times ?? const <ScheduleTimeEntry>[])
        PlanTime(time.localTime, quantity: time.quantityText, unit: time.unit),
    ]),
    meal: schedule?.mealRelation ?? medication.mealRelation ?? 'unspecified',
    repeat: schedule?.repeat ?? const ScheduleRepeat(),
    startDate: schedule?.startDate ?? medication.startDate,
    endDate: schedule == null ? medication.endDate : schedule.endDate,
    rawInstruction: schedule?.rawInstruction ?? medication.rawInstruction,
  );

  String get fullName {
    final strength = this.strength?.trim() ?? '';
    return strength.isEmpty ? name : '$name $strength';
  }

  bool get isComplete =>
      name.trim().isNotEmpty && times.isNotEmpty && repeat.isComplete;

  String get defaultUnit => unitForForm(form);

  /// Null when the times are measured in different ways.
  String? get sharedUnit {
    final units = {for (final time in times) time.unit.trim().toLowerCase()};
    return units.length == 1 ? times.first.unit.trim() : null;
  }

  bool hasTime(String localTime) =>
      times.any((time) => time.localTime == localTime);

  MedicinePlan toggleTime(String localTime) {
    if (hasTime(localTime)) {
      return _copy(
        times: times.where((time) => time.localTime != localTime).toList(),
      );
    }
    if (times.length >= maxTimes) return this;
    // A new time is taken like the others, unless they differ.
    final same = times.map((t) => (t.quantity, t.unit)).toSet().length == 1;
    return _copy(
      times: _sorted([
        ...times,
        PlanTime(
          localTime,
          quantity: same ? times.first.quantity : '1',
          unit: same ? times.first.unit : defaultUnit,
        ),
      ]),
    );
  }

  MedicinePlan withAmount(String localTime, String quantity, {String? unit}) =>
      _copy(
        times: [
          for (final time in times)
            time.localTime == localTime
                ? time.copyWith(quantity: quantity, unit: unit)
                : time,
        ],
      );

  MedicinePlan withMeal(String meal) => _copy(meal: meal);
  MedicinePlan withRepeat(ScheduleRepeat repeat) => _copy(repeat: repeat);

  MedicinePlan withStart(DateTime start) {
    final end = endDate;
    return _copy(
      startDate: start,
      clearEnd: end != null && end.isBefore(start),
    );
  }

  MedicinePlan withEnd(DateTime? end) =>
      _copy(endDate: end, clearEnd: end == null);

  /// Another medicine name. Units the app filled in follow the new form.
  MedicinePlan renamed(String name, {String? strength, String? form}) {
    final before = defaultUnit.toLowerCase();
    final nextForm = form ?? this.form;
    final after = unitForForm(nextForm);
    return MedicinePlan(
      name: name,
      strength: strength,
      form: nextForm,
      times: [
        for (final time in times)
          time.unit.toLowerCase() == before ? time.copyWith(unit: after) : time,
      ],
      meal: meal,
      repeat: repeat,
      startDate: startDate,
      endDate: endDate,
      rawInstruction: rawInstruction,
    );
  }

  bool sameDetailsAs(MemberMedication saved) =>
      name.trim() == saved.displayName &&
      _text(strength) == _text(saved.strength) &&
      _text(form) == _text(saved.dosageForm) &&
      _sameDay(startDate, saved.startDate) &&
      _sameDay(endDate, saved.endDate);

  ScheduleDraft toDraft(String timezone) => ScheduleDraft(
    rawInstruction: rawInstruction,
    mealRelation: meal,
    timezone: timezone,
    startDate: startDate,
    endDate: endDate,
    repeat: repeat,
    times: [
      for (final time in times)
        ScheduleDraftTime(
          period: periodForLocalTime(time.localTime),
          localTime: time.localTime,
          quantityText: time.quantity,
          unit: time.unit,
        ),
    ],
  );

  MedicinePlan _copy({
    List<PlanTime>? times,
    String? meal,
    ScheduleRepeat? repeat,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEnd = false,
  }) => MedicinePlan(
    name: name,
    strength: strength,
    form: form,
    times: times ?? this.times,
    meal: meal ?? this.meal,
    repeat: repeat ?? this.repeat,
    startDate: startDate ?? this.startDate,
    endDate: clearEnd ? null : endDate ?? this.endDate,
    rawInstruction: rawInstruction,
  );

  static List<PlanTime> _sorted(List<PlanTime> times) =>
      times..sort((a, b) => a.localTime.compareTo(b.localTime));

  static String _text(String? value) => value?.trim() ?? '';

  static bool _sameDay(DateTime? a, DateTime? b) =>
      a?.year == b?.year && a?.month == b?.month && a?.day == b?.day;
}

/// "tablet" and "capsule" are certain from the form. A syrup or an inhaler is
/// measured in ways the form does not say, so it stays a plain "dose".
String unitForForm(String? form) {
  final text = form?.toLowerCase() ?? '';
  if (text.contains('tab')) return 'tablet';
  if (text.contains('cap')) return 'capsule';
  return 'dose';
}

String periodForLocalTime(String localTime) {
  final hour = int.tryParse(localTime.split(':').first) ?? 0;
  if (hour >= 5 && hour < 12) return 'morning';
  if (hour >= 12 && hour < 17) return 'afternoon';
  if (hour >= 17 && hour < 21) return 'evening';
  return 'night';
}

/// The plan a prescription line describes. Whatever is not clearly written
/// stays empty, for the user to answer.
MedicinePlan planFromPrescription({
  required String name,
  required String? strength,
  required String? form,
  required String? rawInstruction,
  required String mealRelation,
  required int? durationDays,
  required DateTime today,
}) {
  final prefill = buildRoutinePrefill(
    rawInstruction: rawInstruction,
    mealRelation: mealRelation,
  );
  final unit = unitForForm(form);
  return MedicinePlan(
    name: name,
    strength: strength,
    form: form,
    times: [
      for (final time in prefill?.times ?? const <RoutinePrefillTime>[])
        PlanTime(time.localTime, quantity: time.quantity, unit: unit),
    ],
    meal: scheduleMealRelation(mealRelation),
    // Never daily by default when the paper says otherwise.
    repeat: ScheduleRepeat(
      kind: isNonDailyInstruction(rawInstruction)
          ? RepeatKind.weekdays
          : RepeatKind.daily,
    ),
    startDate: today,
    endDate: durationDays == null || durationDays < 1
        ? null
        : DateTime(today.year, today.month, today.day + durationDays - 1),
    rawInstruction: rawInstruction,
  );
}
