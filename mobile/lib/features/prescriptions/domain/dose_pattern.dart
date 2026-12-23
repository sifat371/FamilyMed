/// Reads a written dose pattern such as `1+0+1` into a routine prefill.
///
/// The pattern is the instruction written on the prescription. Reminder clock
/// times are NOT part of the prescription: they are only editable defaults.
/// Anything missing or unusual yields `null`, and the caller must ask the user.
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

const _defaultSlots = <(String period, String localTime)>[
  ('morning', '08:00'),
  ('afternoon', '13:00'),
  ('night', '20:00'),
];

final _patternPattern = RegExp(
  r'(\d+(?:\.\d+)?)\s*\+\s*(\d+(?:\.\d+)?)\s*\+\s*(\d+(?:\.\d+)?)',
);

/// Maps the extraction meal relation onto the schedule API values.
///
/// The prescription contract uses `any`; the schedule API uses `none`.
/// The schedule API values win everywhere (see docs/CLOSED_TESTING_PLAN.md).
String scheduleMealRelation(String extractionValue) {
  return switch (extractionValue) {
    'before_food' => 'before_food',
    'after_food' => 'after_food',
    'with_food' => 'with_food',
    'any' || 'none' => 'none',
    _ => 'unspecified',
  };
}

/// Builds a prefill from a written instruction, or returns null when the
/// pattern is missing, has an unexpected shape, or is all zero.
RoutinePrefill? buildRoutinePrefill({
  required String? rawInstruction,
  required String? mealRelation,
}) {
  final instruction = rawInstruction?.trim();
  if (instruction == null || instruction.isEmpty) return null;

  final matches = _patternPattern.allMatches(instruction).toList();
  if (matches.length != 1) return null;

  final parts = <double>[];
  for (var group = 1; group <= 3; group++) {
    final value = double.tryParse(matches.single.group(group)!);
    if (value == null || value < 0 || value > 10) return null;
    parts.add(value);
  }
  if (parts.every((value) => value == 0)) return null;

  final times = <RoutinePrefillTime>[];
  for (var index = 0; index < parts.length; index++) {
    final value = parts[index];
    if (value == 0) continue;
    final slot = _defaultSlots[index];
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
