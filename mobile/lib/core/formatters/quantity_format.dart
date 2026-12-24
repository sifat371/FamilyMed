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
  final amount = compactQuantity(quantity);
  if (languageCode != 'bn') return '$amount $unit';
  final word = switch (unit.trim().toLowerCase()) {
    'tablet' || 'tablets' || 'tab' => 'টি ট্যাবলেট',
    'capsule' || 'capsules' || 'cap' => 'টি ক্যাপসুল',
    'ml' => ' মি.লি.',
    'drop' || 'drops' => ' ফোঁটা',
    'puff' || 'puffs' => ' পাফ',
    'spoon' || 'teaspoon' || 'tsp' => ' চামচ',
    _ => ' $unit',
  };
  return '${banglaDigits(amount)}$word';
}
