import 'package:familymed/core/api/api_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('debug builds may use the local development default', () {
    expect(
      releaseApiBaseUrlProblem(
        releaseMode: false,
        defined: false,
        url: 'http://10.0.2.2:8000/api/v1',
      ),
      isNull,
    );
  });

  test('release without a server address refuses clearly', () {
    final problem = releaseApiBaseUrlProblem(
      releaseMode: true,
      defined: false,
      url: 'http://10.0.2.2:8000/api/v1',
    );
    expect(problem, contains('no server address'));
    expect(problem, contains('বিল্ড'));
  });

  test('release with a plain http address refuses', () {
    expect(
      releaseApiBaseUrlProblem(
        releaseMode: true,
        defined: true,
        url: 'http://familymed.example/api/v1',
      ),
      contains('https://'),
    );
  });

  test('release with an https address is accepted', () {
    expect(
      releaseApiBaseUrlProblem(
        releaseMode: true,
        defined: true,
        url: 'https://familymed-api.example.com/api/v1',
      ),
      isNull,
    );
  });
}
