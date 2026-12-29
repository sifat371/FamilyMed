import 'dart:async';

import 'package:familymed/app/app.dart';
import 'package:familymed/core/api/api_config.dart';
import 'package:familymed/core/notifications/reminder_background.dart';
import 'package:familymed/core/problems/problem_reports.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicences);
  final problem = releaseApiBaseUrlProblem(
    releaseMode: kReleaseMode,
    defined: apiBaseUrlDefined,
    url: apiBaseUrl,
  );
  if (problem != null) {
    // Refuse to start rather than talk to the emulator address.
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(problem, textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
    );
    return;
  }
  if (kReleaseMode) {
    final problems = ProblemReports()..listen();
    unawaited(problems.start());
  }
  // Reminders already set keep working without it, so never block the start.
  unawaited(startReminderTopUp().catchError((Object _) {}));
  runApp(const ProviderScope(child: FamilyMedApp()));
}

/// The font's licence asks for its text to come with the app.
Stream<LicenseEntry> _fontLicences() async* {
  yield LicenseEntryWithLineBreaks([
    'Anek Bangla',
  ], await rootBundle.loadString('assets/fonts/OFL-AnekBangla.txt'));
}
