import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_filters.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/remote_session_history/domain/time/local_calendar.dart';
import 'package:remote_control_web/features/remote_session_history/domain/usecases/load_remote_session_history.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/bloc/remote_session_history_bloc.dart';

import '../../../support/history_test_doubles.dart';

const HistoryDeviceFilter tablet = HistoryDeviceFilter(
  id: historyDeviceId,
  publicId: '384-729-142',
  name: 'Tablet Tolva 01',
);

const HistoryTechnicianFilter otherTechnician = HistoryTechnicianFilter(
  id: otherHistoryTechnicianId,
  name: 'Bruno Díaz',
);

void main() {
  late FakeRemoteSessionHistoryRepository repository;
  late StreamController<Object?> invalidations;
  late RemoteSessionHistoryBloc bloc;

  RemoteSessionHistoryBloc build({bool admin = false}) =>
      RemoteSessionHistoryBloc(
        loadHistory: LoadRemoteSessionHistory(repository: repository),
        calendar: const FixedOffsetLocalCalendar(Duration(hours: -3)),
        canFilterByTechnician: admin,
        invalidations: invalidations.stream,
      );

  setUp(() {
    repository = FakeRemoteSessionHistoryRepository();
    invalidations = StreamController<Object?>.broadcast();
    bloc = build();
  });

  tearDown(() async {
    await bloc.close();
    await invalidations.close();
  });

  Future<void> settle() => pumpEventQueue();

  Success<RemoteSessionHistoryPage> pageOf(int count, {int page = 1}) =>
      Success(
        buildHistoryPage(
          buildHistoryEntries(count, offset: (page - 1) * 20),
          page: page,
          total: 45,
        ),
      );

  group('first read', () {
    test('nothing is read until the history is shown', () async {
      await settle();
      expect(repository.requests, isEmpty);
      expect(bloc.state.status, RemoteSessionHistoryStatus.initial);
    });

    test('shown: one read with the defaults, CLOSED newest first', () async {
      repository.responder = (_) =>
          Success(buildHistoryPage(buildHistoryEntries(3)));

      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      expect(repository.requests, hasLength(1));
      final request = repository.requests.single;
      expect(request.page, 1);
      expect(request.limit, 20);
      expect(request.status, RemoteSessionStatus.closed);
      expect(request.deviceId, isNull);
      expect(request.technicianId, isNull);
      expect(request.dateFrom, isNull);
      expect(request.dateTo, isNull);
      expect(bloc.state.status, RemoteSessionHistoryStatus.loaded);
      // The backend's order is kept as received.
      final items = bloc.state.visibleResult!.items;
      expect(items, hasLength(3));
      for (var i = 1; i < items.length; i++) {
        expect(items[i - 1].createdAt.isAfter(items[i].createdAt), isTrue);
      }
    });

    test('shown again with nothing new: no second read', () async {
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      bloc
        ..add(const RemoteSessionHistoryHidden())
        ..add(const RemoteSessionHistoryShown());
      await settle();

      expect(repository.requests, hasLength(1));
    });

    test('an empty history is loaded, not a failure', () async {
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      expect(bloc.state.status, RemoteSessionHistoryStatus.loaded);
      expect(bloc.state.visibleResult!.isEmpty, isTrue);
      expect(bloc.state.failure, isNull);
    });
  });

  group('roles', () {
    test(
      'a technician never sends technicianId, whatever the filters',
      () async {
        bloc
          ..add(const RemoteSessionHistoryShown())
          ..add(
            const RemoteSessionHistoryFiltersChanged(
              RemoteSessionHistoryFilters(technician: otherTechnician),
            ),
          );
        await settle();

        expect(
          repository.requests.map((r) => r.technicianId),
          everyElement(isNull),
        );
        expect(bloc.state.filters.technician, isNull);
        expect(bloc.state.knownTechnicians, isEmpty);
      },
    );

    test(
      'an admin filters by technician and learns technicians from rows',
      () async {
        await bloc.close();
        bloc = build(admin: true);
        repository.responder = (request) => Success(
          buildHistoryPage([
            ...buildHistoryEntries(1),
            ...buildHistoryEntries(
              1,
              offset: 1,
              technicianId: otherHistoryTechnicianId,
              technicianName: 'Bruno Díaz',
            ),
          ]),
        );

        bloc.add(const RemoteSessionHistoryShown());
        await settle();
        expect(bloc.state.knownTechnicians.map((t) => t.name), [
          'Ana Torres',
          'Bruno Díaz',
        ]);

        bloc.add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(technician: otherTechnician),
          ),
        );
        await settle();

        expect(repository.requests.last.technicianId, otherHistoryTechnicianId);
        expect(repository.requests.last.page, 1);
      },
    );

    test('403 is shown as a failure and kept apart from a logout', () async {
      repository.responder = (_) => const Failed(ForbiddenFailure());

      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      expect(bloc.state.status, RemoteSessionHistoryStatus.failure);
      expect(bloc.state.failure, isA<ForbiddenFailure>());
      expect(bloc.state.visibleResult, isNull);
    });
  });

  group('filters', () {
    test('device filter sends the UUID, never the public id', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(device: tablet),
          ),
        );
      await settle();

      expect(repository.requests.last.deviceId, historyDeviceId);
      expect(repository.requests.last.deviceId, isNot('384-729-142'));
    });

    test('status filter', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(status: RemoteSessionStatus.connecting),
          ),
        );
      await settle();

      expect(repository.requests.last.status, RemoteSessionStatus.connecting);
    });

    test('dates are sent as local day boundaries', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(
              fromDay: CalendarDay(2026, 12, 1),
              toDay: CalendarDay(2026, 12, 7),
            ),
          ),
        );
      await settle();

      final request = repository.requests.last;
      expect(request.dateFrom!.instant, DateTime.utc(2026, 12, 1, 3));
      expect(request.dateTo!.instant, DateTime.utc(2026, 12, 8, 3));
      expect(request.dateTo!.offset, const Duration(hours: -3));
    });

    test('an invalid range is never sent', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(
              fromDay: CalendarDay(2026, 12, 9),
              toDay: CalendarDay(2026, 12, 1),
            ),
          ),
        );
      await settle();

      expect(repository.requests, hasLength(1)); // only the first read
      expect(bloc.state.failure, isA<ValidationFailure>());
      expect(bloc.state.visibleResult, isNull);
    });

    test(
      'a filter change goes back to page 1 and drops the old rows',
      () async {
        repository.responder = (request) => pageOf(20, page: request.page);
        bloc
          ..add(const RemoteSessionHistoryShown())
          ..add(const RemoteSessionHistoryPageRequested(2));
        await settle();
        expect(bloc.state.page, 2);

        repository.holdRequests = true;
        bloc.add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(device: tablet),
          ),
        );
        await settle();

        expect(bloc.state.page, 1);
        expect(bloc.state.isLoading, isTrue);
        // The rows of the previous filter are not shown for the new one.
        expect(bloc.state.visibleResult, isNull);
        expect(repository.pending.single.request.page, 1);
      },
    );

    test('clearing the filters', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(
          const RemoteSessionHistoryFiltersChanged(
            RemoteSessionHistoryFilters(device: tablet),
          ),
        )
        ..add(const RemoteSessionHistoryFiltersCleared());
      await settle();

      expect(bloc.state.filters.isDefault, isTrue);
      expect(repository.requests.last.deviceId, isNull);
    });
  });

  group('pagination', () {
    test('next page, last page', () async {
      repository.responder = (request) => request.page == 3
          ? pageOf(5, page: 3)
          : pageOf(20, page: request.page);

      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      expect(bloc.state.visibleResult!.hasNext, isTrue);

      bloc.add(const RemoteSessionHistoryPageRequested(2));
      await settle();
      expect(repository.requests.last.page, 2);

      bloc.add(const RemoteSessionHistoryPageRequested(3));
      await settle();
      expect(bloc.state.visibleResult!.hasNext, isFalse);
      expect(bloc.state.visibleResult!.items, hasLength(5));
    });

    test('page size change goes back to page 1', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(const RemoteSessionHistoryPageRequested(2))
        ..add(const RemoteSessionHistoryPageSizeChanged(50));
      await settle();

      expect(repository.requests.last.limit, 50);
      expect(repository.requests.last.page, 1);
      expect(bloc.state.limit, 50);
    });

    test('a page size outside 20/50/100 is ignored', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(const RemoteSessionHistoryPageSizeChanged(500));
      await settle();

      expect(repository.requests, hasLength(1));
      expect(bloc.state.limit, 20);
    });

    test('the page is kept within the contract (1–10000)', () async {
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(const RemoteSessionHistoryPageRequested(20000));
      await settle();

      expect(repository.requests.last.page, 10000);
    });

    test('a page past the last one is out of range, not an error', () async {
      repository.responder = (request) => Success(
        RemoteSessionHistoryPage(
          items: const [],
          page: request.page,
          limit: 20,
          total: 45,
          totalPages: 3,
        ),
      );
      bloc
        ..add(const RemoteSessionHistoryShown())
        ..add(const RemoteSessionHistoryPageRequested(7));
      await settle();

      expect(bloc.state.status, RemoteSessionHistoryStatus.loaded);
      expect(bloc.state.visibleResult!.isBeyondLastPage, isTrue);
      expect(bloc.state.visibleResult!.lastPage, 3);
    });
  });

  group('late answers', () {
    test('an older answer arriving after a newer one is dropped', () async {
      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      bloc.add(
        const RemoteSessionHistoryFiltersChanged(
          RemoteSessionHistoryFilters(device: tablet),
        ),
      );
      await settle();
      expect(repository.pending, hasLength(2));

      // The newest answers first…
      repository.complete(
        1,
        Success(buildHistoryPage(buildHistoryEntries(1, offset: 7))),
      );
      await settle();
      final shown = bloc.state.visibleResult;
      expect(shown!.items.single.device.name, 'Tablet 7');

      // …and the old one, for the previous filter, arrives late.
      repository.complete(0, Success(buildHistoryPage(buildHistoryEntries(9))));
      await settle();

      expect(bloc.state.visibleResult, shown);
      expect(bloc.state.filters.device, tablet);
    });

    test('an older failure never replaces newer rows', () async {
      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      bloc.add(const RemoteSessionHistoryPageSizeChanged(50));
      await settle();

      repository.complete(1, pageOf(3));
      await settle();
      repository.complete(0, const Failed(ServerFailure()));
      await settle();

      expect(bloc.state.status, RemoteSessionHistoryStatus.loaded);
      expect(bloc.state.failure, isNull);
      expect(bloc.state.visibleResult!.items, hasLength(3));
    });

    test('quick page changes: only the last page is applied', () async {
      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      repository.complete(0, pageOf(20));
      await settle();

      bloc
        ..add(const RemoteSessionHistoryPageRequested(2))
        ..add(const RemoteSessionHistoryPageRequested(3));
      await settle();
      repository.complete(2, pageOf(5, page: 3));
      repository.complete(1, pageOf(20, page: 2));
      await settle();

      expect(bloc.state.page, 3);
      expect(bloc.state.visibleResult!.page, 3);
    });

    test('closing during a read: the answer goes nowhere', () async {
      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      await bloc.close();
      repository.complete(0, pageOf(3));
      await settle();

      expect(bloc.isClosed, isTrue);
      expect(bloc.state.visibleResult, isNull);
    });
  });

  group('errors and retry', () {
    test('a failed read shows no rows; REINTENTAR reads again', () async {
      repository.responder = (_) => const Failed(historyTimeout);
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      expect(bloc.state.failure, isA<TimeoutFailure>());

      repository.responder = (_) => pageOf(2);
      bloc.add(const RemoteSessionHistoryRefreshRequested());
      await settle();

      expect(bloc.state.failure, isNull);
      expect(bloc.state.visibleResult!.items, hasLength(2));
      expect(repository.requests, hasLength(2));
    });

    test('401 is reported for the console to sign out', () async {
      repository.responder = (_) => const Failed(AuthFailure());
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      expect(bloc.state.lastFailure, isA<AuthFailure>());
    });

    test('a failed refresh keeps the rows of the same query', () async {
      repository.responder = (_) => pageOf(4);
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      repository.responder = (_) => const Failed(NetworkFailure());
      bloc.add(const RemoteSessionHistoryRefreshRequested());
      await settle();

      expect(bloc.state.status, RemoteSessionHistoryStatus.loaded);
      expect(bloc.state.visibleResult!.items, hasLength(4));
      expect(bloc.state.refreshFailure, isA<NetworkFailure>());
    });

    test('while refreshing, the rows of the same query stay', () async {
      repository.responder = (_) => pageOf(4);
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryRefreshRequested());
      await settle();

      expect(bloc.state.isRefreshing, isTrue);
      expect(bloc.state.visibleResult!.items, hasLength(4));
    });
  });

  group('invalidation by the own session', () {
    test('before the first read: ignored', () async {
      invalidations.add(null);
      await settle();

      expect(repository.requests, isEmpty);
      expect(bloc.state.isStale, isFalse);
    });

    test('while hidden: marked stale, read once when shown again', () async {
      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      bloc.add(const RemoteSessionHistoryHidden());
      await settle();

      invalidations
        ..add(null)
        ..add(null);
      await settle();
      expect(repository.requests, hasLength(1));
      expect(bloc.state.isStale, isTrue);

      bloc.add(const RemoteSessionHistoryShown());
      await settle();
      expect(repository.requests, hasLength(2));
      expect(bloc.state.isStale, isFalse);
    });

    test('while visible: read again, keeping the rows meanwhile', () async {
      repository.responder = (_) => pageOf(2);
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      repository.holdRequests = true;
      invalidations.add(null);
      await settle();

      expect(repository.requests, hasLength(2));
      expect(bloc.state.isRefreshing, isTrue);
      expect(bloc.state.visibleResult, isNotNull);
    });

    test('a burst during a read is coalesced into one more read', () async {
      repository.holdRequests = true;
      bloc.add(const RemoteSessionHistoryShown());
      await settle();

      for (var i = 0; i < 5; i++) {
        invalidations.add(null);
      }
      await settle();
      expect(repository.requests, hasLength(1));

      repository.complete(0, pageOf(2));
      await settle();
      expect(repository.requests, hasLength(2));

      repository.complete(1, pageOf(3));
      await settle();
      expect(repository.requests, hasLength(2));
      expect(bloc.state.visibleResult!.items, hasLength(3));
    });

    test('the subscription ends with the BLoC', () async {
      await bloc.close();
      expect(invalidations.hasListener, isFalse);
    });
  });

  group('scoped from the start (device detail, Prompt 31)', () {
    RemoteSessionHistoryBloc scoped({bool admin = false}) =>
        RemoteSessionHistoryBloc(
          loadHistory: LoadRemoteSessionHistory(repository: repository),
          calendar: const FixedOffsetLocalCalendar(Duration(hours: -3)),
          canFilterByTechnician: admin,
          invalidations: invalidations.stream,
          initialFilters: const RemoteSessionHistoryFilters(
            device: tablet,
            technician: otherTechnician,
          ),
        );

    test('the first read already carries deviceId, never a technician id '
        'for a tecnico', () async {
      final device = scoped();
      device.add(const RemoteSessionHistoryShown());
      await settle();

      final request = repository.requests.single;
      expect(request.deviceId, historyDeviceId);
      expect(request.technicianId, isNull);
      expect(request.status, RemoteSessionStatus.closed);
      expect(device.state.filters.technician, isNull);
      await device.close();
    });

    test('pages keep the device filter', () async {
      repository.responder = (request) => pageOf(20, page: request.page);
      final device = scoped();
      device.add(const RemoteSessionHistoryShown());
      await settle();
      device.add(const RemoteSessionHistoryPageRequested(2));
      await settle();

      expect(repository.requests.map((r) => (r.page, r.deviceId)), [
        (1, historyDeviceId),
        (2, historyDeviceId),
      ]);
      await device.close();
    });

    test('close stops following invalidations at once', () async {
      final device = scoped();
      device.add(const RemoteSessionHistoryShown());
      await settle();
      expect(device.isListening, isTrue);

      final closing = device.close();
      expect(device.isListening, isFalse);
      await closing;
      expect(device.isClosed, isTrue);
    });
  });
}
