import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('amounts read naturally in both languages', () {
    expect(doseAmount('1.000', 'Tablet', 'en'), '1 Tablet');
    expect(doseAmount('1', 'Tablet', 'bn'), '১টি ট্যাবলেট');
    expect(doseAmount('2', 'capsule', 'bn'), '২টি ক্যাপসুল');
    // A unit we do not know stays exactly as it was written.
    expect(doseAmount('5', 'ml', 'en'), '5 ml');
  });

  testWidgets('Bangla times name the part of the day', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('bn'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    for (final (time, text) in [
      ('00:30', 'রাত ১২:৩০'),
      ('05:00', 'ভোর ৫:০০'),
      ('08:05', 'সকাল ৮:০৫'),
      ('12:00', 'দুপুর ১২:০০'),
      ('16:15', 'বিকাল ৪:১৫'),
      ('18:30', 'সন্ধ্যা ৬:৩০'),
      ('21:00', 'রাত ৯:০০'),
    ]) {
      expect(formatLocalTime12h(context, time), text, reason: time);
    }
  });
}
