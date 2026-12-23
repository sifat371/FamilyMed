/// Reads a written dose pattern such as `1+0+1` into a routine prefill.
///
/// The pattern is the instruction written on the prescription. Reminder clock
/// times are NOT part of the prescription: they are only editable defaults.
/// The routine model is daily only. Anything missing, unclean, non-daily or
/// conditional yields `null`, and the caller must ask the user.
library;

class RoutinePrefillTime {
  const RoutinePrefillTime({
    required this.period,
    required this.localTime,
    required this.quantity,
  });

  /// morning | afternoon | evening | night (matches the schedule API).
  final String period;

  /// HH:mm default, editable by the user.
  final String localTime;

  /// Quantity as written in the prescription, e.g. `1` or `0.5`.
  final String quantity;
}

class RoutinePrefill {
  const RoutinePrefill({
    required this.rawInstruction,
    required this.mealRelation,
    required this.times,
  });

  final String rawInstruction;
  final String mealRelation;
  final List<RoutinePrefillTime> times;
}

const _slots3 = <(String period, String localTime)>[
  ('morning', '08:00'),
  ('afternoon', '13:00'),
  ('night', '20:00'),
];

const _slots4 = <(String period, String localTime)>[
  ('morning', '08:00'),
  ('afternoon', '13:00'),
  ('evening', '17:00'),
  ('night', '20:00'),
];

final _patternPattern = RegExp(
  r'(\d+(?:\.\d+)?)(?:\s*\+\s*(\d+(?:\.\d+)?)){2,3}',
);

/// Wording that means the medicine is not a plain daily routine.
/// Matched against the normalised (ASCII digits, lowercase) instruction.
final _nonDailyPatterns = <RegExp>[
  RegExp(r'\bweek', caseSensitive: false),
  RegExp(r'\bmonth', caseSensitive: false),
  RegExp(r'\bevery\b', caseSensitive: false),
  RegExp(r'\balternate', caseSensitive: false),
  RegExp(r'\bsos\b', caseSensitive: false),
  RegExp(r'\bprn\b', caseSensitive: false),
  RegExp(r'\bstat\b', caseSensitive: false),
  RegExp(r'\bif needed\b', caseSensitive: false),
  RegExp(r'\bas needed\b', caseSensitive: false),
  RegExp(r'\bevery other\b', caseSensitive: false),
  RegExp(r'প্রয়োজনে'),
  RegExp(r'সপ্তাহ'),
  RegExp(r'মাস'),
  RegExp(r'একদিন\s*পর'),
  RegExp(r'দিন\s*পর\s*পর'),
];

/// Converts Bangla digits to ASCII so `১+০+১` reads like `1+0+1`.
String normalizeInstructionDigits(String value) {
  const bangla = '০১২৩৪৫৬৭৮৯';
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final index = bangla.indexOf(char);
    buffer.write(index >= 0 ? index.toString() : char);
  }
  return buffer.toString();
}

/// True when the instruction says the medicine is not a plain daily routine.
bool isNonDailyInstruction(String? rawInstruction) {
  if (rawInstruction == null) return false;
  final text = normalizeInstructionDigits(rawInstruction);
  return _nonDailyPatterns.any((pattern) => pattern.hasMatch(text));
}

/// Maps the extraction meal relation onto the schedule API vocabulary.
///
/// Both `any` and `none` mean no meal relation. Unknown values are `unspecified`.
String scheduleMealRelation(String extractionValue) {
  return switch (extractionValue) {
    'before_food' => 'before_food',
    'after_food' => 'after_food',
    'with_food' => 'with_food',
    'any' || 'none' => 'none',
    _ => 'unspecified',
  };
}

/// Builds a prefill only when the instruction holds exactly one clean 3- or 4-slot
/// daily pattern and no non-daily wording. Otherwise returns null and the caller asks the user.
RoutinePrefill? buildRoutinePrefill({
  required String? rawInstruction,
  required String? mealRelation,
}) {
  final instruction = rawInstruction?.trim();
  if (instruction == null || instruction.isEmpty) return null;
  if (isNonDailyInstruction(instruction)) return null;

  final text = normalizeInstructionDigits(instruction);
  final matches = _patternPattern.allMatches(text).toList();
  if (matches.length != 1) return null;

  final slotTexts = matches.single.group(0)!.split('+');
  final parts = <double>[];
  for (final slot in slotTexts) {
    final value = double.tryParse(slot.trim());
    if (value == null || value < 0 || value > 10) return null;
    parts.add(value);
  }
  if (parts.every((value) => value == 0)) return null;

  final slots = parts.length == 4 ? _slots4 : _slots3;
  final times = <RoutinePrefillTime>[];
  for (var index = 0; index < parts.length; index++) {
    final value = parts[index];
    if (value == 0) continue;
    final slot = slots[index];
    times.add(
      RoutinePrefillTime(
        period: slot.$1,
        localTime: slot.$2,
        quantity: _formatQuantity(value),
      ),
    );
  }

  return RoutinePrefill(
    rawInstruction: instruction,
    mealRelation: scheduleMealRelation(mealRelation ?? 'unspecified'),
    times: times,
  );
}

String _formatQuantity(double value) {
  return value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();
}
