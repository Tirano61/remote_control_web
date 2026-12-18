import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/browser/local_storage_changes.dart';
import '../../domain/storage/user_token_storage.dart';

/// Browser backed implementation of [UserTokenStorage].
///
/// On Flutter Web `shared_preferences` writes to `window.localStorage`, which
/// is what allows the session to survive a page refresh — and what makes every
/// tab of the browser profile share it.
///
/// SECURITY TRADE-OFF (documented deliberately):
///
/// * `localStorage` is readable by any JavaScript running on the origin, so a
///   successful XSS would expose the User JWT. The alternative — an HttpOnly,
///   SameSite cookie issued by the backend — is not available: the current
///   contract returns the token in the JSON body and expects
///   `Authorization: Bearer`. Changing that is a backend change and is out of
///   scope here.
/// * The exposure window is bounded: User JWTs live 2h and there is no refresh
///   token, so a leaked token expires on its own.
/// * Only the token and the id of its user are persisted. The password is never
///   written anywhere, and the user profile is always re-fetched from
///   `GET /auth/check-status` instead of being cached locally.
/// * Hardening that belongs to later stages: a strict Content-Security-Policy
///   for `web/index.html`, and moving to HttpOnly cookies if the backend
///   contract ever offers them.
class BrowserUserTokenStorage implements UserTokenStorage {
  BrowserUserTokenStorage({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  /// Storage key. Namespaced to avoid clashing with anything else on the origin.
  ///
  /// The token and its owner are one value, so another tab can never read the
  /// token of one login next to the user of another.
  static const String sessionKey = 'remote_control_web.user_session';

  /// The bare token, as it was kept up to WEB Prompt 39. Read once, so that an
  /// update of the console does not sign anybody out, and then removed.
  static const String legacyTokenKey = 'remote_control_web.user_token';

  final SharedPreferencesAsync _preferences;

  @override
  late final Stream<void> externalChanges = localStorageChanges(const {
    sessionKey,
  });

  @override
  Future<StoredUserToken?> read() async {
    final stored = UserTokenCodec.decode(
      await _preferences.getString(sessionKey),
    );
    if (stored != null) return stored;
    final legacy = await _preferences.getString(legacyTokenKey);
    if (legacy == null || legacy.isEmpty) return null;
    return StoredUserToken(token: legacy, userId: null);
  }

  @override
  Future<void> save(StoredUserToken token) async {
    await _preferences.setString(sessionKey, UserTokenCodec.encode(token));
    await _preferences.remove(legacyTokenKey);
  }

  @override
  Future<void> clear() async {
    await _preferences.remove(sessionKey);
    await _preferences.remove(legacyTokenKey);
  }
}

/// The stored format, kept apart so it can be tested without a browser:
///
/// ```json
/// { "token": "<user jwt>", "userId": "<user uuid>" }
/// ```
abstract final class UserTokenCodec {
  static String encode(StoredUserToken stored) =>
      jsonEncode({'token': stored.token, 'userId': stored.userId});

  /// `null` for anything that is not exactly that.
  static StoredUserToken? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final token = decoded['token'];
    final userId = decoded['userId'];
    if (token is! String || token.isEmpty) return null;
    return StoredUserToken(
      token: token,
      userId: userId is String && userId.isNotEmpty ? userId : null,
    );
  }
}
