import 'package:equatable/equatable.dart';

/// What is persisted of a user session: the User JWT, and whose it is.
///
/// Every tab of a browser profile shares the one stored token, so a tab has to
/// be able to tell its own session, renewed, from somebody else's. The owner is
/// the `id` the backend answered with; nothing is read out of the JWT itself.
class StoredUserToken extends Equatable {
  const StoredUserToken({required this.token, required this.userId});

  final String token;

  /// `null` for a token stored before owners were: whose it is is only known
  /// once the backend says so.
  final String? userId;

  @override
  List<Object?> get props => [token, userId];

  @override
  String toString() => 'StoredUserToken(userId: $userId, token: <redacted>)';
}

/// Persistence port for the User JWT.
///
/// Domain and presentation depend only on this interface; whether the token
/// lives in browser storage, in memory, or anywhere else is a data layer
/// decision.
abstract interface class UserTokenStorage {
  /// The persisted User JWT, or `null` when there is none.
  Future<StoredUserToken?> read();

  /// Persists the User JWT, replacing any previous one.
  Future<void> save(StoredUserToken token);

  /// Removes the persisted User JWT.
  Future<void> clear();

  /// Somebody else — another tab — may have changed what [read] answers.
  Stream<void> get externalChanges;
}
