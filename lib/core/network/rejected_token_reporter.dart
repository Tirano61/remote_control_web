import 'api_client.dart';
import 'api_exception.dart';

/// Tells which User JWT a `401` was about.
///
/// A `Failure` only says that *a* token was refused. By the time it is handled
/// the stored one may be another — a new login, made in this tab or in another —
/// and dropping that one would end a session nobody refused. This wraps the one
/// [ApiClient] of the application, so no feature has to remember to report it.
class RejectedTokenReporter implements ApiClient {
  const RejectedTokenReporter({
    required ApiClient client,
    required void Function(String token) onTokenRejected,
  }) : _client = client,
       _onTokenRejected = onTokenRejected;

  final ApiClient _client;
  final void Function(String token) _onTokenRejected;

  @override
  Future<ApiResponse> get(
    String path, {
    String? bearerToken,
    Map<String, dynamic>? queryParameters,
    Future<void>? cancelled,
  }) => _reporting(
    bearerToken,
    _client.get(
      path,
      bearerToken: bearerToken,
      queryParameters: queryParameters,
      cancelled: cancelled,
    ),
  );

  @override
  Future<ApiListResponse> getList(
    String path, {
    String? bearerToken,
    Map<String, dynamic>? queryParameters,
  }) => _reporting(
    bearerToken,
    _client.getList(
      path,
      bearerToken: bearerToken,
      queryParameters: queryParameters,
    ),
  );

  @override
  Future<ApiResponse> post(
    String path, {
    Map<String, dynamic>? body,
    String? bearerToken,
  }) => _reporting(
    bearerToken,
    _client.post(path, body: body, bearerToken: bearerToken),
  );

  @override
  Future<ApiResponse> patch(
    String path, {
    required Map<String, dynamic> body,
    String? bearerToken,
  }) => _reporting(
    bearerToken,
    _client.patch(path, body: body, bearerToken: bearerToken),
  );

  @override
  Future<ApiResponse> delete(String path, {String? bearerToken}) =>
      _reporting(bearerToken, _client.delete(path, bearerToken: bearerToken));

  Future<T> _reporting<T>(String? bearerToken, Future<T> request) async {
    try {
      return await request;
    } on HttpApiException catch (exception) {
      if (exception.statusCode == 401 && bearerToken != null) {
        _onTokenRejected(bearerToken);
      }
      rethrow;
    }
  }
}
