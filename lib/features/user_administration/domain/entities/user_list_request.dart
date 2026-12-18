import 'package:equatable/equatable.dart';

import '../../../../core/pagination/paged_result.dart';
import '../../../auth/domain/entities/user_role.dart';
import 'administered_user.dart';

typedef UserPage = PagedResult<AdministeredUser>;

/// Search and filters of the list of accounts. The backend applies them, over
/// all the accounts: nothing is filtered here.
class UserFilters extends Equatable {
  /// [search] is normalized to what the backend takes; see [normalizeSearch].
  UserFilters({String search = '', this.role, this.isActive})
    : search = normalizeSearch(search);

  const UserFilters.none() : search = '', role = null, isActive = null;

  /// Longest search the contract accepts.
  static const int maxSearchLength = 100;

  /// Part of the name or of the email. Empty: not filtered by it.
  final String search;

  /// Accounts holding this role, alone or with others.
  final UserRole? role;

  /// `null`: active and inactive ones.
  final bool? isActive;

  bool get isNarrowed => search.isNotEmpty || role != null || isActive != null;

  /// The backend trims it and refuses a null character, which only a paste can
  /// bring.
  static String normalizeSearch(String text) =>
      text.replaceAll('\u0000', '').trim();

  UserFilters copyWith({
    String? search,
    UserRole? Function()? role,
    bool? Function()? isActive,
  }) => UserFilters(
    search: search ?? this.search,
    role: role == null ? this.role : role(),
    isActive: isActive == null ? this.isActive : isActive(),
  );

  @override
  List<Object?> get props => [search, role, isActive];
}

/// Exactly what one `GET /auth/users` asks for.
class UserListRequest extends Equatable {
  const UserListRequest({
    required this.filters,
    required this.page,
    required this.limit,
  });

  final UserFilters filters;
  final int page;
  final int limit;

  @override
  List<Object?> get props => [filters, page, limit];
}
