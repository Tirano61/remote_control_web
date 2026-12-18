import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/auth/data/storage/browser_user_token_storage.dart';
import 'package:remote_control_web/features/auth/domain/storage/user_token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final Map<String, String> values = {};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

void main() {
  const stored = StoredUserToken(token: 'jwt', userId: 'user-1');

  late _Preferences preferences;
  late BrowserUserTokenStorage storage;

  setUp(() {
    preferences = _Preferences();
    storage = BrowserUserTokenStorage(preferences: preferences);
  });

  test('one value holds the token and its owner, and nothing else', () async {
    await storage.save(stored);

    expect(preferences.values, {
      BrowserUserTokenStorage.sessionKey: '{"token":"jwt","userId":"user-1"}',
    });
    expect(await storage.read(), stored);

    await storage.clear();
    expect(preferences.values, isEmpty);
    expect(await storage.read(), isNull);
  });

  test('a token of a previous version is read, without an owner, and goes '
      'with the first save', () async {
    preferences.values[BrowserUserTokenStorage.legacyTokenKey] = 'old-jwt';
    expect(
      await storage.read(),
      const StoredUserToken(token: 'old-jwt', userId: null),
    );

    await storage.save(stored);
    expect(preferences.values.keys, [BrowserUserTokenStorage.sessionKey]);
  });

  test('signing out leaves no token of a previous version either', () async {
    preferences.values[BrowserUserTokenStorage.legacyTokenKey] = 'old-jwt';
    await storage.clear();
    expect(preferences.values, isEmpty);
  });

  test('anything else stored there is nothing', () {
    for (final raw in [
      null,
      '',
      'jwt',
      '[]',
      '{}',
      '{"token":""}',
      '{"token":7,"userId":"a"}',
    ]) {
      expect(UserTokenCodec.decode(raw), isNull, reason: '$raw');
    }
  });

  test('toString never shows the token', () {
    expect(stored.toString(), isNot(contains('jwt')));
  });
}
