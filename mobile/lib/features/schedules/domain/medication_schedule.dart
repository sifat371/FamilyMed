class ScheduleTimeEntry {
  const ScheduleTimeEntry({
    required this.id,
    required this.period,
    required this.localTime,
    required this.quantityText,
    required this.unit,
    required this.sortOrder,
  });

  final String id;
  final String period;
  final String localTime;
  final String quantityText;
  final String unit;
  final int sortOrder;

  factory ScheduleTimeEntry.fromJson(Map<String, dynamic> json) {
    return ScheduleTimeEntry(
      id: json['id'].toString(),
      period: json['period'].toString(),
      localTime: _minuteTime(json['local_time'].toString()),
      quantityText: json['quantity'].toString(),
      unit: json['unit'].toString(),
      sortOrder: json['sort_order'] as int,
    );
  }
}

class ScheduleDraftTime {
  const ScheduleDraftTime({
    required this.period,
    required this.localTime,
    required this.quantityText,
    required this.unit,
  });

  final String period;
  final String localTime;
  final String quantityText;
  final String unit;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'period': period,
    'local_time': _minuteTime(localTime),
    'quantity': quantityText,
    'unit': unit.trim(),
  };
}

enum RepeatKind { daily, weekdays, interval }

/// Which days a routine falls on.
class ScheduleRepeat {
  const ScheduleRepeat({
    this.kind = RepeatKind.daily,
    this.weekdays = const {},
    this.intervalDays = minInterval,
  });

  static const minInterval = 2;
  static const maxInterval = 30;

  final RepeatKind kind;

  /// ISO weekdays: 1 is Monday, 7 is Sunday.
  final Set<int> weekdays;

  /// Counted from the routine's start date.
  final int intervalDays;

  bool get isComplete => kind != RepeatKind.weekdays || weekdays.isNotEmpty;

  ScheduleRepeat withKind(RepeatKind kind) => ScheduleRepeat(
    kind: kind,
    weekdays: weekdays,
    intervalDays: intervalDays,
  );

  ScheduleRepeat withInterval(int days) =>
      ScheduleRepeat(kind: kind, weekdays: weekdays, intervalDays: days);

  ScheduleRepeat toggleWeekday(int day) => ScheduleRepeat(
    kind: kind,
    weekdays: weekdays.contains(day)
        ? ({...weekdays}..remove(day))
        : {...weekdays, day},
    intervalDays: intervalDays,
  );

  /// The next dose days of an every-few-days routine, today included.
  List<DateTime> comingDays({
    required DateTime from,
    required DateTime today,
    int count = 3,
  }) {
    final passed = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
    final first = passed <= 0
        ? 0
        : (passed + intervalDays - 1) ~/ intervalDays * intervalDays;
    return [
      for (var i = 0; i < count; i++)
        DateTime(from.year, from.month, from.day + first + i * intervalDays),
    ];
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'repeat_kind': kind.name,
    'weekdays': kind == RepeatKind.weekdays
        ? (weekdays.toList()..sort())
        : null,
    'interval_days': kind == RepeatKind.interval ? intervalDays : null,
  };

  factory ScheduleRepeat.fromJson(Map<String, dynamic> json) {
    final kind = json['repeat_kind']?.toString() ?? RepeatKind.daily.name;
    return ScheduleRepeat(
      // An unknown rhythm fails loudly: showing it as daily would be unsafe.
      kind: RepeatKind.values.byName(kind),
      weekdays: {
        for (final day in (json['weekdays'] as List<dynamic>?) ?? const [])
          day as int,
      },
      intervalDays: json['interval_days'] as int? ?? minInterval,
    );
  }
}

class ScheduleDraft {
  const ScheduleDraft({
    this.rawInstruction,
    this.mealRelation,
    required this.timezone,
    required this.startDate,
    this.endDate,
    this.repeat = const ScheduleRepeat(),
    required this.times,
  });

  final String? rawInstruction;
  final String? mealRelation;
  final String timezone;
  final DateTime startDate;
  final DateTime? endDate;
  final ScheduleRepeat repeat;
  final List<ScheduleDraftTime> times;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'raw_instruction': _nullableText(rawInstruction),
    'meal_relation': mealRelation,
    'timezone': timezone,
    'start_date': _dateOnly(startDate),
    'end_date': endDate == null ? null : _dateOnly(endDate!),
    ...repeat.toJson(),
    'times': times.map((item) => item.toJson()).toList(growable: false),
  };
}

class MedicationSchedule {
  const MedicationSchedule({
    required this.id,
    required this.memberMedicationId,
    this.rawInstruction,
    this.mealRelation,
    required this.timezone,
    required this.startDate,
    this.endDate,
    this.repeat = const ScheduleRepeat(),
    required this.status,
    required this.times,
  });

  final String id;
  final String memberMedicationId;
  final String? rawInstruction;
  final String? mealRelation;
  final String timezone;
  final DateTime startDate;
  final DateTime? endDate;
  final ScheduleRepeat repeat;
  final String status;
  final List<ScheduleTimeEntry> times;

  factory MedicationSchedule.fromJson(Map<String, dynamic> json) {
    return MedicationSchedule(
      id: json['id'].toString(),
      memberMedicationId: json['member_medication_id'].toString(),
      rawInstruction: json['raw_instruction'] as String?,
      mealRelation: json['meal_relation'] as String?,
      timezone: json['timezone'].toString(),
      startDate: DateTime.parse(json['start_date'].toString()),
      endDate: json['end_date'] == null
          ? null
          : DateTime.parse(json['end_date'].toString()),
      repeat: ScheduleRepeat.fromJson(json),
      status: json['status'].toString(),
      times: (json['times'] as List<dynamic>)
          .map(
            (item) => ScheduleTimeEntry.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(growable: false),
    );
  }
}

String _minuteTime(String value) {
  final parts = value.split(':');
  if (parts.length < 2) return value;
  return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
}

String _dateOnly(DateTime value) {
  final year = value.year.toString().padLeft(4, '0');
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

String? _nullableText(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
