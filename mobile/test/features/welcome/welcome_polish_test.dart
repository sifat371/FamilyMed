import 'package:familymed/features/today/presentation/today_screen.dart';
import 'package:familymed/features/welcome/presentation/welcome_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Locale locale, Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: child,
  );
}

void main() {
  for (final locale in const [Locale('en'), Locale('bn')]) {
    testWidgets('welcome fits 360x640 at 1.5x text in ${locale.languageCode}',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _app(
          locale,
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: const WelcomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(locale);
      expect(find.text(l10n.ctWelcomeAiNote), findsOneWidget);
      expect(find.text(l10n.ctWelcomeScanBody), findsOneWidget);
      // Any RenderFlex overflow fails the test through the framework.
      expect(tester.takeException(), isNull);
    });
  }

  test('greeting follows the time of day in both languages', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final bn = await AppLocalizations.delegate.load(const Locale('bn'));
    expect(greetingForTime(en, DateTime(2026, 12, 23, 8)), 'Good morning');
    expect(greetingForTime(en, DateTime(2026, 12, 23, 13)), 'Good afternoon');
    expect(greetingForTime(en, DateTime(2026, 12, 23, 20)), 'Good evening');
    expect(greetingForTime(bn, DateTime(2026, 12, 23, 8)), bn.ctGreetingMorning);
    expect(bn.ctGreetingMorning, isNot(en.ctGreetingMorning));
  });
}
