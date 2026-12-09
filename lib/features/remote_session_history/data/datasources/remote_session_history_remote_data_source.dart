import '../../../../core/network/api_client.dart';
import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/entities/remote_session_history_request.dart';
import '../models/remote_session_history_dto.dart';
import '../rfc3339.dart';

/// REST access to `GET /remote-sessions/history`, as documented in
/// `docs/backend/ENDPOINTS.md`.
///
/// Only documented query parameters are ever sent: the backend answers `400`
/// to any other one.
abstract interface class RemoteSessionHistoryRemoteDataSource {
  Future<RemoteSessionHistoryPage> fetch({
    required RemoteSessionHistoryRequest request,
    required String token,
  });
}

class RemoteSessionHistoryRemoteDataSourceImpl
    implements RemoteSessionHistoryRemoteDataSource {
  const RemoteSessionHistoryRemoteDataSourceImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  /// The literal segment `history` is routed before `:id` by the backend.
  static const String historyPath = '/remote-sessions/history';

  static const String pageParam = 'page';
  static const String limitParam = 'limit';
  static const String statusParam = 'status';
  static const String deviceIdParam = 'deviceId';
  static const String technicianIdParam = 'technicianId';
  static const String dateFromParam = 'dateFrom';
  static const String dateToParam = 'dateTo';

  final ApiClient _apiClient;

  /// The query string of [request]. Absent filters are left out, never sent
  /// empty.
  static Map<String, String> queryOf(RemoteSessionHistoryRequest request) {
    final dateFrom = request.dateFrom;
    final dateTo = request.dateTo;
    return {
      pageParam: '${request.page}',
      limitParam: '${request.limit}',
      statusParam: request.status.wireValue,
      if (request.deviceId != null) deviceIdParam: request.deviceId!,
      if (request.technicianId != null)
        technicianIdParam: request.technicianId!,
      if (dateFrom != null) dateFromParam: formatRfc3339(dateFrom),
      if (dateTo != null) dateToParam: formatRfc3339(dateTo),
    };
  }

  @override
  Future<RemoteSessionHistoryPage> fetch({
    required RemoteSessionHistoryRequest request,
    required String token,
  }) async {
    final response = await _apiClient.get(
      historyPath,
      bearerToken: token,
      queryParameters: queryOf(request),
    );
    return RemoteSessionHistoryDto.pageFromJson(response.data);
  }
}
