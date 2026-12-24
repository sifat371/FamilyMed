/// "আম্মা" becomes "আম্মার", "করিম" becomes "করিমের". Names in Latin letters
/// and unusual endings take a hyphen, which is always correct.
String banglaPossessive(String name) {
  final text = name.trim();
  if (text.isEmpty) return text;
  final last = text.runes.last;
  final vowelSign = last >= 0x09BE && last <= 0x09CC;
  final vowel = last >= 0x0985 && last <= 0x0994;
  if (vowelSign || vowel) return '$textর';
  final consonant = last >= 0x0995 && last <= 0x09B9;
  if (consonant) return '$textের';
  return '$text-এর';
}
