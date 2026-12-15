import 'package:assetqr/domain/dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parse', () {
    test('takes YYYY-MM-DD and nothing else', () {
      expect(ServiceDate.parse('2026-03-10'), const ServiceDate(2026, 3, 10));
      expect(
        ServiceDate.parse('  2026-03-10 '),
        const ServiceDate(2026, 3, 10),
      );
      for (final bad in <String?>[
        null,
        '',
        '10-03-2026',
        '2026/03/10',
        '2026-3-10',
        'today',
        '2026-13-01',
        '2026-00-10',
        '2026-03-00',
      ]) {
        expect(ServiceDate.parse(bad), isNull, reason: '$bad');
      }
    });

    test(
      'rejects a day that does not exist rather than rolling it forward',
      () {
        // The failure that matters: 31 April silently becoming 1 May would
        // back-date or forward-date a visit by a day without anyone seeing it.
        expect(ServiceDate.parse('2026-04-31'), isNull);
        expect(ServiceDate.parse('2026-02-30'), isNull);
        expect(
          ServiceDate.parse('2026-02-29'),
          isNull,
        ); // 2026 is not a leap year
        expect(ServiceDate.parse('2024-02-29'), const ServiceDate(2024, 2, 29));
      },
    );
  });

  test('daysUntil counts calendar days in both directions', () {
    const a = ServiceDate(2026, 3, 10);
    const b = ServiceDate(2026, 3, 13);
    expect(a.daysUntil(b), 3);
    expect(b.daysUntil(a), -3);
    expect(a.daysUntil(a), 0);
    // Across a month, a year and a leap day.
    expect(
      const ServiceDate(2026, 1, 31).daysUntil(const ServiceDate(2026, 2, 1)),
      1,
    );
    expect(
      const ServiceDate(2024, 2, 28).daysUntil(const ServiceDate(2024, 3, 1)),
      2,
    );
    expect(
      const ServiceDate(2025, 12, 31).daysUntil(const ServiceDate(2026, 1, 1)),
      1,
    );
  });

  group('plusMonths', () {
    test('adds whole months', () {
      expect(
        const ServiceDate(2024, 4, 18).plusMonths(60),
        const ServiceDate(2029, 4, 18),
      );
      expect(
        const ServiceDate(2026, 1, 15).plusMonths(1),
        const ServiceDate(2026, 2, 15),
      );
      expect(
        const ServiceDate(2026, 12, 1).plusMonths(1),
        const ServiceDate(2027, 1, 1),
      );
      expect(
        const ServiceDate(2026, 3, 10).plusMonths(0),
        const ServiceDate(2026, 3, 10),
      );
    });

    test('clamps to the last day of a shorter month', () {
      // A warranty is written in months. Rolling 31 January forward to 3 March
      // would hand out days of cover the manufacturer never gave.
      expect(
        const ServiceDate(2026, 1, 31).plusMonths(1),
        const ServiceDate(2026, 2, 28),
      );
      expect(
        const ServiceDate(2024, 1, 31).plusMonths(1),
        const ServiceDate(2024, 2, 29),
      );
      expect(
        const ServiceDate(2026, 3, 31).plusMonths(1),
        const ServiceDate(2026, 4, 30),
      );
      expect(
        const ServiceDate(2026, 8, 31).plusMonths(12),
        const ServiceDate(2027, 8, 31),
      );
    });
  });

  test('labels read the way a person writes a date', () {
    expect(const ServiceDate(2026, 3, 10).label, '10 Mar 2026');
    expect(const ServiceDate(2026, 3, 10).iso, '2026-03-10');
    expect(const ServiceDate(2026, 11, 1).iso, '2026-11-01');
    expect(clockLabel(DateTime(2026, 3, 10, 9, 4)), '09:04');
    expect(stampLabel(DateTime(2026, 3, 10, 16, 45)), '10 Mar 2026 16:45');
  });

  test('months read as years and months', () {
    expect(monthsLabel(0), '0 months');
    expect(monthsLabel(1), '1 month');
    expect(monthsLabel(11), '11 months');
    expect(monthsLabel(12), '1 year');
    expect(monthsLabel(14), '1 year 2 months');
    expect(monthsLabel(60), '5 years');
  });

  test('ordering is by calendar, not by string', () {
    expect(
      const ServiceDate(2026, 3, 9).isBefore(const ServiceDate(2026, 3, 10)),
      isTrue,
    );
    expect(
      const ServiceDate(2027, 1, 1).isAfter(const ServiceDate(2026, 12, 31)),
      isTrue,
    );
    final days = <ServiceDate>[
      const ServiceDate(2026, 3, 10),
      const ServiceDate(2025, 12, 1),
      const ServiceDate(2026, 1, 9),
    ]..sort();
    expect(days.map((d) => d.iso).toList(), <String>[
      '2025-12-01',
      '2026-01-09',
      '2026-03-10',
    ]);
  });
}
