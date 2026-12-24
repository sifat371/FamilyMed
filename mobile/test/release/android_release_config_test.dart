import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Shrinking only happens in release builds, so nothing else in this suite
/// notices when it removes something the app looks up by name. Both rules below
/// fix failures seen on a device: a crash at launch, and no reminders at all.
void main() {
  test('ML Kit start-up registrars keep their constructors', () {
    final rules = File('android/app/proguard-rules.pro').readAsStringSync();
    expect(
      rules,
      matches(
        RegExp(r'implements com\.google\.firebase\.components\.ComponentRegistrar \{\s*<init>\(\);'),
      ),
    );
  });

  test('the notification icon named in Dart exists and survives shrinking', () {
    final scheduler = File(
      'lib/core/notifications/flutter_notification_scheduler.dart',
    ).readAsStringSync();
    final icon = RegExp(r"'@drawable/(\w+)'").firstMatch(scheduler)!.group(1)!;
    const res = 'android/app/src/main/res';
    expect(File('$res/drawable/$icon.xml').existsSync(), isTrue);
    expect(
      File('$res/raw/keep.xml').readAsStringSync(),
      contains('@drawable/$icon'),
    );
  });

  test('the receiver behind the Taken button is declared', () {
    // Without it the button is shown but pressing it does nothing.
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains(
        'com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver',
      ),
    );
  });
}
