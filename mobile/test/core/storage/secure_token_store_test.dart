import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/storage/secure_token_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const tokens = AuthTokens(accessToken: 'access', refreshToken: 'refresh');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, String> saved;
  late bool refusesToSave;

  setUp(() {
    saved = {};
    refusesToSave = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments as Map;
      final key = arguments['key'] as String;
      switch (call.method) {
        case 'read':
          return saved[key];
        case 'delete':
          saved.remove(key);
        case 'write':
          if (refusesToSave && key.contains('refresh')) {
            throw PlatformException(code: 'Exception encountered');
          }
          saved[key] = arguments['value'] as String;
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('a saved session is there for the next start', () async {
    await SecureTokenStore().write(tokens);
    expect((await SecureTokenStore().read())?.refreshToken, 'refresh');
  });

  test('a phone that cannot save still lets the user in, until closed', () async {
    refusesToSave = true;
    final store = SecureTokenStore();
    await store.write(tokens);

    expect((await store.read())?.accessToken, 'access');
    expect(saved, isEmpty); // Half a session is never left behind.
    expect(await SecureTokenStore().read(), isNull);

    await store.clear();
    expect(await store.read(), isNull);
  });
}
