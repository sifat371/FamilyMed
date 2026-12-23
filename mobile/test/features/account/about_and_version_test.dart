import 'dart:io';

import 'package:familymed/core/app_info.dart';
import 'package:familymed/features/account/presentation/about_card.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Locale locale) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: const Scaffold(
      body: SingleChildScrollView(child: AboutCard()),
    ),
  );
}

void main() {
  test('app version constant matches pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*(\S+)', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull);
    expect(match!.group(1), '$appVersionName+$appBuildNumber');
  });

  for (final locale in const [Locale('en'), Locale('bn')]) {
    testWidgets('about card explains not-medical-advice in ${locale.languageCode}',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 640),
          textScaler: TextScaler.linear(1.5),
        ),
        child: _host(locale),
      ));
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(locale);
      expect(find.byKey(const Key('aboutCard')), findsOneWidget);
      expect(find.text(l10n.ctNotMedicalAdvice), findsOneWidget);
      expect(find.text(l10n.ctMedicineDataNote), findsOneWidget);
      expect(find.byKey(const Key('appVersionTile')), findsOneWidget);
      // No support email is built in, so no support row is shown.
      expect(find.byKey(const Key('supportTile')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
