import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_builder.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/app/console/device_board/device_diagnostics_presentation.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/format/history_labels.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/history_test_doubles.dart';

/// WEB Prompt 33: the shared wording, thresholds and classification of the
/// `diagnostics` of `GET /devices`.
void main() {
  const argentina = FixedOffsetLocalCalendar(Duration(hours: -3));
  final now = DateTime.utc(2026, 12, 14, 12);

  group('battery', () {
    test('5-6. levels as a percentage, 0 and 100 included', () {
      expect(batteryLevelLabel(0), '0 %');
      expect(batteryLevelLabel(10), '10 %');
      expect(batteryLevelLabel(25), '25 %');
      expect(batteryLevelLabel(78), '78 %');
      expect(batteryLevelLabel(100), '100 %');
    });

    test('7. an unknown level is No disponible, never 0 %', () {
      expect(batteryLevelLabel(null), 'No disponible');
      expect(BatteryLevelBand.of(null), isNull);
    });

    test('bands at their edges: 0–20 low, 21–50 intermediate, 51–100 '
        'sufficient', () {
      for (final (level, band) in [
        (0, BatteryLevelBand.low),
        (10, BatteryLevelBand.low),
        (20, BatteryLevelBand.low),
        (21, BatteryLevelBand.intermediate),
        (25, BatteryLevelBand.intermediate),
        (50, BatteryLevelBand.intermediate),
        (51, BatteryLevelBand.sufficient),
        (78, BatteryLevelBand.sufficient),
        (100, BatteryLevelBand.sufficient),
      ]) {
        expect(BatteryLevelBand.of(level), band, reason: '$level');
      }
    });

    test('41. every band has words, not only a colour', () {
      expect(BatteryLevelBand.low.label, 'Batería baja');
      expect(BatteryLevelBand.intermediate.label, 'Batería intermedia');
      expect(BatteryLevelBand.sufficient.label, 'Batería suficiente');
    });

    test('the icon fills in proportion to the level', () {
      expect(batteryBars(0), 0);
      expect(batteryBars(10), 1);
      expect(batteryBars(25), 2);
      expect(batteryBars(50), 3);
      expect(batteryBars(78), 5);
      expect(batteryBars(100), 6);
    });
  });

  group('charging', () {
    test('9-11. true, false and null read exactly as reported', () {
      expect(chargingLabel(true), 'Cargando');
      expect(chargingLabel(false), 'No está cargando');
      expect(chargingLabel(null), 'No disponible');
    });

    test('false never claims there is no charger', () {
      for (final value in [true, false, null]) {
        expect(chargingLabel(value).toLowerCase(), isNot(contains('cargador')));
      }
      expect(kNotChargingNote, contains('puede seguir conectada'));
    });
  });

  group('installed version', () {
    test('12-13. version and build as Android reported them', () {
      expect(
        installedVersionLabel(
          const DeviceDiagnostics(appVersion: '1.4.8', appBuildNumber: '48'),
        ),
        '1.4.8 (48)',
      );
      expect(
        installedVersionLabel(const DeviceDiagnostics(appVersion: '1.4.8')),
        '1.4.8',
      );
      expect(
        installedVersionLabel(const DeviceDiagnostics(appBuildNumber: '48')),
        'compilación 48',
      );
      expect(installedVersionLabel(const DeviceDiagnostics()), isNull);
      expect(installedVersionLabel(null), isNull);
    });

    test('14. the declared version is compared, never substituted', () {
      AppVersionComparison compare(String? declared, String? reported) =>
          AppVersionComparison.of(
            buildDevice(
              appVersion: declared,
              diagnostics: reported == null
                  ? null
                  : DeviceDiagnostics(appVersion: reported),
            ),
          );

      expect(compare(null, null), AppVersionComparison.none);
      expect(compare('  ', null), AppVersionComparison.none);
      expect(compare('1.0.0', null), AppVersionComparison.declaredOnly);
      expect(compare(null, '1.4.8'), AppVersionComparison.reportedOnly);
      expect(compare('1.4.8', '1.4.8'), AppVersionComparison.matchesDeclared);
      expect(compare(' 1.4.8 ', '1.4.8'), AppVersionComparison.matchesDeclared);
      expect(
        compare('1.0.0', '1.4.8'),
        AppVersionComparison.differsFromDeclared,
      );
    });

    test('the notes: a difference is not called an error, an unreported '
        'version is not verified', () {
      final differs = installedVersionNote(
        buildDevice(
          appVersion: '1.0.0',
          diagnostics: const DeviceDiagnostics(appVersion: '1.4.8'),
        ),
      );
      expect(differs, contains('Versión registrada: 1.0.0'));
      expect(differs, contains('no indica por sí sola un error'));

      final declaredOnly = installedVersionNote(
        buildDevice(appVersion: '1.0.0'),
      );
      expect(declaredOnly, contains('no informó su versión'));
      expect(declaredOnly, contains('(1.0.0) no está verificada'));

      expect(
        installedVersionNote(
          buildDevice(
            appVersion: '1.4.8',
            diagnostics: const DeviceDiagnostics(appVersion: '1.4.8'),
          ),
        ),
        'Informada por Android. Coincide con la versión registrada.',
      );
      expect(
        installedVersionNote(
          buildDevice(
            appVersion: null,
            diagnostics: const DeviceDiagnostics(appVersion: '1.4.8'),
          ),
        ),
        'Informada por Android.',
      );
    });
  });

  group('age of the report', () {
    DiagnosticsFreshness at(Duration age) =>
        DiagnosticsFreshness.of(now.subtract(age), now);

    test('16. no reportedAt: unknown, never recent', () {
      expect(DiagnosticsFreshness.of(null, now), DiagnosticsFreshness.unknown);
      expect(DiagnosticsFreshness.unknown.isWarning, isTrue);
    });

    test('19. up to 15 minutes: recent, no warning', () {
      expect(at(Duration.zero), DiagnosticsFreshness.recent);
      expect(at(const Duration(minutes: 5)), DiagnosticsFreshness.recent);
      expect(at(const Duration(minutes: 15)), DiagnosticsFreshness.recent);
      expect(DiagnosticsFreshness.recent.isWarning, isFalse);
      expect(DiagnosticsFreshness.recent.shortLabel, isNull);
    });

    test('20. more than 15 minutes: possibly outdated', () {
      expect(
        at(const Duration(minutes: 15, seconds: 1)),
        DiagnosticsFreshness.possiblyOutdated,
      );
      expect(
        at(const Duration(hours: 24)),
        DiagnosticsFreshness.possiblyOutdated,
      );
      expect(
        DiagnosticsFreshness.possiblyOutdated.label,
        'Diagnóstico posiblemente desactualizado',
      );
    });

    test('21. more than 24 hours: old', () {
      expect(
        at(const Duration(hours: 24, seconds: 1)),
        DiagnosticsFreshness.old,
      );
      expect(at(const Duration(days: 40)), DiagnosticsFreshness.old);
      expect(DiagnosticsFreshness.old.label, 'Diagnóstico antiguo');
    });

    test('17. a future instant: no negative age, no misleading message', () {
      // A clock a few seconds apart is still "just now".
      expect(at(const Duration(seconds: -30)), DiagnosticsFreshness.recent);
      expect(at(const Duration(minutes: -1)), DiagnosticsFreshness.recent);
      // Beyond that the age is unknown, and said so.
      final ahead = at(const Duration(hours: -2));
      expect(ahead, DiagnosticsFreshness.aheadOfClock);
      expect(ahead.label, 'Antigüedad desconocida');
      expect(ahead.note, contains('posterior a la hora de este equipo'));
      for (final value in DiagnosticsFreshness.values) {
        expect(value.note, isNot(contains('hace -')));
        expect(value.label, isNot(contains('-')));
      }
    });

    test('instants in any zone compare as instants', () {
      final reported = DateTime.utc(2026, 12, 14, 11, 50);
      expect(
        DiagnosticsFreshness.of(reported, now.toLocal()),
        DiagnosticsFreshness.recent,
      );
      expect(
        DiagnosticsFreshness.of(reported.toLocal(), now),
        DiagnosticsFreshness.recent,
      );
    });

    test('the thresholds are the documented ones', () {
      expect(kDiagnosticsPossiblyOutdatedAfter, const Duration(minutes: 15));
      expect(kDiagnosticsOldAfter, const Duration(hours: 24));
      expect(kLowBatteryMaxLevel, 20);
      expect(kIntermediateBatteryMaxLevel, 50);
    });
  });

  group('report date', () {
    test('15/18. local time, the formatter of every other date', () {
      final instant = DateTime.utc(2026, 12, 14, 12);
      expect(
        diagnosticsReportedAtLabel(argentina, instant),
        '14/12/2026 09:00',
      );
      expect(
        diagnosticsReportedAtLabel(argentina, instant),
        historyDateTimeLabel(argentina, instant),
      );
      // 01:30 UTC is still the previous evening in UTC−3.
      expect(
        diagnosticsReportedAtLabel(
          argentina,
          DateTime.utc(2026, 12, 15, 1, 30),
        ),
        '14/12/2026 22:30',
      );
    });

    test('16. no date: No disponible', () {
      expect(diagnosticsReportedAtLabel(argentina, null), 'No disponible');
    });

    test('22-23. the note never turns a report into presence', () {
      final online = diagnosticsReportedAtNote(buildDevice(), isCurrent: true);
      final offline = diagnosticsReportedAtNote(
        buildDevice(isOnline: false),
        isCurrent: true,
      );
      final gone = diagnosticsReportedAtNote(buildDevice(), isCurrent: false);

      for (final note in [online, offline, gone]) {
        expect(note, contains('No indica que la tablet esté conectada ahora'));
      }
      expect(offline, contains('está desconectada'));
      expect(gone, contains('Últimos datos conocidos'));
      expect(gone, isNot(contains('desconectada')));
    });
  });

  group('board row', () {
    test('24-25. no diagnostics, or nothing the row shows: no line', () {
      expect(hasRowDiagnostics(null), isFalse);
      expect(hasRowDiagnostics(const DeviceDiagnostics()), isFalse);
      expect(hasRowDiagnostics(DeviceDiagnostics(reportedAt: now)), isFalse);
      expect(diagnosticsSemanticSummary(null, now), isNull);
    });

    test('44. partial: only what is known', () {
      expect(
        hasRowDiagnostics(const DeviceDiagnostics(batteryLevel: 0)),
        isTrue,
      );
      expect(
        hasRowDiagnostics(const DeviceDiagnostics(isCharging: false)),
        isTrue,
      );
      expect(
        hasRowDiagnostics(const DeviceDiagnostics(appBuildNumber: '48')),
        isTrue,
      );
      expect(
        diagnosticsSemanticSummary(
          DeviceDiagnostics(batteryLevel: 12, reportedAt: now),
          now,
        ),
        'batería 12 % (baja)',
      );
    });

    test('41. the row reads out its values and its age', () {
      final diagnostics = DeviceDiagnostics(
        appVersion: '1.4.8',
        appBuildNumber: '48',
        batteryLevel: 78,
        isCharging: true,
        reportedAt: now.subtract(const Duration(hours: 30)),
      );
      expect(
        diagnosticsSemanticSummary(diagnostics, now),
        'batería 78 % (suficiente), cargando, app 1.4.8 (48), '
        'diagnóstico antiguo',
      );
      expect(
        diagnosticsRowTooltip(argentina, diagnostics, now),
        'Diagnóstico Android\n'
        'Batería: 78 %\n'
        'Carga: Cargando\n'
        'Versión instalada: 1.4.8 (48)\n'
        'Último diagnóstico: 13/12/2026 03:00\n'
        'Diagnóstico antiguo',
      );
    });

    test('a recent report adds no warning to the tooltip', () {
      final tooltip = diagnosticsRowTooltip(
        argentina,
        DeviceDiagnostics(batteryLevel: 40, reportedAt: now),
        now,
      );
      expect(tooltip, endsWith('Último diagnóstico: 14/12/2026 09:00'));
      expect(tooltip, contains('Carga: No disponible'));
      expect(tooltip, contains('Versión instalada: No disponible'));
    });
  });

  group('43. no authority from diagnostics', () {
    test('the action and its availability ignore every diagnostic value', () {
      final variants = <DeviceDiagnostics?>[
        null,
        const DeviceDiagnostics(),
        DeviceDiagnostics(
          appVersion: '9.9.9',
          appBuildNumber: '999',
          batteryLevel: 100,
          isCharging: true,
          reportedAt: now,
        ),
        DeviceDiagnostics(
          batteryLevel: 1,
          isCharging: false,
          reportedAt: now.subtract(const Duration(days: 3)),
        ),
      ];

      for (final isOnline in [true, false]) {
        final outcomes = {
          for (final diagnostics in variants)
            () {
              final entry = buildDeviceBoard(
                devices: [
                  buildDevice(isOnline: isOnline, diagnostics: diagnostics),
                ],
                requests: [buildSupportRequest(isDeviceOnline: isOnline)],
                liveSession: null,
                isSessionVerified: true,
                technicianId: technicianId,
              ).single;
              return (entry.action, entry.canTakeRequest, entry.assistance);
            }(),
        };
        expect(outcomes, hasLength(1), reason: 'isOnline: $isOnline');
        expect(
          outcomes.single.$1,
          DeviceBoardAction.takeRequest,
          reason: 'isOnline: $isOnline',
        );
        expect(outcomes.single.$2, isOnline);
      }
    });
  });
}
