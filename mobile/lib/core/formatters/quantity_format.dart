String compactQuantity(String value) {
  final parsed = double.tryParse(value.trim());
  if (parsed == null) return value.trim();
  if (parsed == parsed.truncateToDouble()) {
    return parsed.toInt().toString();
  }
  return parsed
      .toStringAsFixed(6)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String banglaDigits(String value) => value.replaceAllMapped(
  RegExp('[0-9]'),
  (match) => String.fromCharCode(0x09E6 + int.parse(match[0]!)),
);

/// "1 Tablet", or "১টি ট্যাবলেট" in Bangla. A unit written by the user that is
/// not on the list is shown exactly as they wrote it.
String doseAmount(String quantity, String unit, String languageCode) {
  final amount = _halves(compactQuantity(quantity));
  if (languageCode != 'bn') return '$amount ${_plural(amount, unit.trim())}';
  final word = unitName(unit, languageCode);
  final counted = const {'ট্যাবলেট', 'ক্যাপসুল', 'ডোজ'}.contains(word);
  return '${banglaDigits(amount)}${counted ? 'টি' : ''} $word';
}

/// "tablets", or "ট্যাবলেট".
String unitName(String unit, String languageCode) => languageCode != 'bn'
    ? _plural('2', unit.trim())
    : switch (unit.trim().toLowerCase()) {
        'tablet' || 'tablets' || 'tab' => 'ট্যাবলেট',
        'capsule' || 'capsules' || 'cap' => 'ক্যাপসুল',
        'dose' || 'doses' => 'ডোজ',
        'ml' => 'মি.লি.',
        'drop' || 'drops' => 'ফোঁটা',
        'puff' || 'puffs' => 'পাফ',
        'spoon' || 'teaspoon' || 'tsp' => 'চামচ',
        _ => unit,
      };

/// "½" and "1½", as people write them.
String _halves(String amount) => amount == '0.5'
    ? '½'
    : amount.endsWith('.5')
    ? amount.replaceFirst('.5', '½')
    : amount;

/// The amount alone, for a button.
String shortAmount(String quantity, String languageCode) {
  final amount = _halves(compactQuantity(quantity));
  return languageCode == 'bn' ? banglaDigits(amount) : amount;
}

/// "2 tablets". Only for the units the app itself writes.
String _plural(String amount, String unit) {
  const known = {'tablet', 'capsule', 'dose', 'drop', 'puff', 'spoon'};
  final value = double.tryParse(amount.replaceFirst('½', '.5')) ?? 1;
  return value > 1 && known.contains(unit.toLowerCase()) ? '${unit}s' : unit;
}

String latinDigits(String value) => value.replaceAllMapped(
  RegExp('[০-৯]'),
  (match) => '${match[0]!.codeUnitAt(0) - 0x09E6}',
);
