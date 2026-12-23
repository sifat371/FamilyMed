import 'package:familymed/app/app.dart';
import 'package:familymed/core/api/api_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  runApp(const ProviderScope(child: FamilyMedApp()));
}
