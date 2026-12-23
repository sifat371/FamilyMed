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

const _term = r'(?:\d+\s*/\s*\d+|\d+(?:\.\d+)?|½)';

/// A whole 3- or 4-slot pattern. The guards stop a match from starting or ending
/// inside a longer token: `1/2+0+0` must never read as `2+0+0`.
final _patternPattern = RegExp(
  '(?<![\\w./+½-])$_term(?:\\s*\\+\\s*$_term){2,3}(?!\\s*[+/½]|[\\w.]*\\w)',
);

/// `for 7 days`, `x 3d`, `1 month`: a length, not a frequency.
final _durationPattern = RegExp(
  r'(?:\b(?:for|x)\s*)?\d+\s*(?:days?|d|weeks?|wks?|months?|din)\b'
  r'|\d+\s*(?:দিন|সপ্তাহ|মাস)(?![\u0980-\u09FF])',
  caseSensitive: false,
);

final _everyDayPattern = RegExp(
  r'\b(?:every\s?day|daily)\b|প্রতিদিন|দৈনিক',
  caseSensitive: false,
);

/// Everything else that may stand beside a daily pattern without changing it.
final _harmlessPatterns = <RegExp>[
  RegExp(
    r'(?:\b(?:\d+\s*)?(?:min|mins|minutes?)\s+)?\b(?:before|after|with)\s+(?:the\s+)?(?:food|meals?)\b',
    caseSensitive: false,
  ),
  RegExp(r'\b(?:on\s+)?(?:an\s+)?empty\s+stomach\b', caseSensitive: false),
  RegExp(
    r'(?:খাবার(?:ের)?|খাওয\u09BCার)\s*(?:\d+\s*মিনিট\s*)?(?:আগে|পরে|পর|সাথে|সঙ্গে)',
  ),
  RegExp(r'(?:ভরা|খালি)\s*পেটে'),
  RegExp(r'\b(?:ac|pc|continued?|cont|tabs?|tablets?|caps?|capsules?)\b', caseSensitive: false),
  RegExp(r'চলবে'),
  _everyDayPattern,
];

/// Wording that means the medicine is not a plain daily routine.
/// Matched after lengths such as "1 month" are taken out.
final _nonDailyPatterns = <RegExp>[
  RegExp(
    r'\b(?:week|month|fortnight|every|alternate|alt|sos|prn|stat|if|when|needed|required)',
    caseSensitive: false,
  ),
  RegExp(r'প্রয\u09BCোজন|সপ্তাহ|মাসে|একদিন\s*পর|দিন\s*পর|হলে|যখন'),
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
  // Bangla letters with a dot arrive composed or decomposed; compare one form.
  return buffer.toString().replaceAll('\u09DF', '\u09AF\u09BC');
}

/// True when the instruction says the medicine is not a plain daily routine.
bool isNonDailyInstruction(String? rawInstruction) {
  if (rawInstruction == null) return false;
  final text = normalizeInstructionDigits(rawInstruction)
      .replaceAll(_durationPattern, ' ')
      .replaceAll(_everyDayPattern, ' ');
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

  // Any word we do not understand may change the dose, so nothing is prefilled.
  var rest = text.replaceFirst(matches.single.group(0)!, ' ');
  final lengths = _durationPattern.allMatches(rest).length;
  if (lengths > 1) return null;
  for (final pattern in _harmlessPatterns) {
    rest = rest.replaceAll(pattern, ' ');
  }
  rest = rest.replaceAll(_durationPattern, ' ');
  if (rest.replaceAll(RegExp(r'[\s.,;:|()\-]'), '').isNotEmpty) return null;

  final slotTexts = matches.single.group(0)!.split('+');
  final parts = <double>[];
  for (final slot in slotTexts) {
    final value = _parseSlot(slot);
    if (value == null || value < 0 || value > 4) return null;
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

/// Whole numbers, decimals, and the two fractions used for split tablets.
double? _parseSlot(String slot) {
  return switch (slot.replaceAll(RegExp(r'\s'), '')) {
    '½' || '1/2' => 0.5,
    '1/4' => 0.25,
    final text => double.tryParse(text),
  };
}

String _formatQuantity(double value) {
  return value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();
}
