import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/warranty.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nothing in this app knows a manufacturer's warranty. These tests are about
/// the one thing it may claim: arithmetic over figures somebody entered, with
/// those figures shown as the basis.
void main() {
  const identity = AssetIdentity(
    assetType: 'Split AC 1.5 TR',
    installDate: ServiceDate(2024, 4, 18),
    warranty: WarrantyTerms(
      months: 60,
      startDate: ServiceDate(2024, 4, 18),
      startBasis: 'commissioning date',
      source: 'Invoice VLT-4471',
      covers: 'compressor only',
    ),
  );

  group('no warranty recorded', () {
    test('is not a finding that the warranty has lapsed', () {
      // The sentence this whole tool exists to avoid is "warranty expired"
      // said about an asset nobody entered a warranty for.
      const bare = AssetIdentity(assetType: 'Split AC 1.5 TR');
      final verdict = deriveWarranty(bare, const ServiceDate(2026, 3, 10));
      expect(verdict.status, WarrantyStatus.noneRecorded);
      expect(verdict.headline, 'NO WARRANTY RECORDED for this asset');
      expect(verdict.headline.toLowerCase(), isNot(contains('expired')));
      expect(verdict.headline.toLowerCase(), isNot(contains('lapsed')));
      expect(verdict.caveats.single, WarrantyVerdict.noneRecordedMeaning);
      expect(
        WarrantyVerdict.noneRecordedMeaning,
        contains('NOT a record that the warranty has lapsed'),
      );
    });

    test('has no basis, because there is nothing to base it on', () {
      final verdict = deriveWarranty(null, const ServiceDate(2026, 3, 10));
      expect(verdict.status, WarrantyStatus.noneRecorded);
      expect(verdict.basis, isEmpty);
      expect(verdict.expiresOn, isNull);
      expect(verdict.daysRemaining, isNull);
      expect(verdict.isWithinTerm, isFalse);
    });
  });

  group('the arithmetic', () {
    test('a date inside the term is inside the term', () {
      final verdict = deriveWarranty(identity, const ServiceDate(2026, 3, 10));
      expect(verdict.status, WarrantyStatus.withinTerm);
      expect(verdict.isWithinTerm, isTrue);
      expect(verdict.expiresOn, const ServiceDate(2029, 4, 18));
      expect(verdict.daysRemaining, greaterThan(0));
    });

    test('the last day of cover is inside, the next day is not', () {
      expect(
        deriveWarranty(identity, const ServiceDate(2029, 4, 18)).status,
        WarrantyStatus.withinTerm,
      );
      expect(
        deriveWarranty(identity, const ServiceDate(2029, 4, 19)).status,
        WarrantyStatus.expired,
      );
      expect(
        deriveWarranty(identity, const ServiceDate(2029, 4, 18)).daysRemaining,
        0,
      );
      expect(
        deriveWarranty(identity, const ServiceDate(2029, 4, 19)).daysRemaining,
        -1,
      );
    });

    test('a date before the term starts is still "within", and says why', () {
      // Asking about a day before the warranty began is odd but not expired,
      // and the basis prints both dates so a reader can see it.
      final verdict = deriveWarranty(identity, const ServiceDate(2024, 1, 1));
      expect(verdict.status, WarrantyStatus.withinTerm);
      expect(
        verdict.basis,
        contains('Running from: 18 Apr 2024 (commissioning date)'),
      );
      expect(verdict.basis, contains('Compared against: 1 Jan 2024'));
    });

    test('past the term says when it ended, not just that it did', () {
      final verdict = deriveWarranty(identity, const ServiceDate(2030, 1, 1));
      expect(verdict.status, WarrantyStatus.expired);
      expect(verdict.headline, contains('ended 18 Apr 2029'));
    });

    test('a month-length term clamps instead of overflowing', () {
      const janEnd = AssetIdentity(
        assetType: 'Pump',
        warranty: WarrantyTerms(months: 1, startDate: ServiceDate(2026, 1, 31)),
      );
      expect(
        deriveWarranty(janEnd, const ServiceDate(2026, 2, 28)).status,
        WarrantyStatus.withinTerm,
      );
      expect(
        deriveWarranty(janEnd, const ServiceDate(2026, 3, 1)).status,
        WarrantyStatus.expired,
      );
    });
  });

  group('the basis is always shown', () {
    test('every figure the verdict came from is in it', () {
      final verdict = deriveWarranty(identity, const ServiceDate(2026, 3, 10));
      expect(verdict.basis, <String>[
        'Term entered: 5 years (60 months)',
        'Running from: 18 Apr 2024 (commissioning date)',
        'Last day of cover: 18 Apr 2029',
        'Compared against: 10 Mar 2026',
        'Taken from: Invoice VLT-4471',
        'Stated cover: compressor only',
      ]);
    });

    test('terms with no source are marked UNVERIFIED in the verdict', () {
      // Not only in a README: a figure nobody can check against paperwork is
      // marked where the verdict is read.
      const unsourced = AssetIdentity(
        assetType: 'Pump',
        warranty: WarrantyTerms(
          months: 12,
          startDate: ServiceDate(2026, 1, 1),
          covers: 'whole unit',
        ),
      );
      final verdict = deriveWarranty(unsourced, const ServiceDate(2026, 3, 10));
      expect(verdict.status, WarrantyStatus.withinTerm);
      expect(
        verdict.caveats.any((c) => c.startsWith('UNVERIFIED:')),
        isTrue,
        reason: verdict.caveats.toString(),
      );
    });

    test(
      'terms with no stated cover say what "within the term" does not mean',
      () {
        const noCover = AssetIdentity(
          assetType: 'Split AC',
          warranty: WarrantyTerms(
            months: 12,
            startDate: ServiceDate(2026, 1, 1),
            source: 'Invoice 9',
          ),
        );
        final verdict = deriveWarranty(noCover, const ServiceDate(2026, 3, 10));
        expect(
          verdict.caveats.any(
            (c) => c.contains('not that this particular fault is'),
          ),
          isTrue,
        );
      },
    );

    test('a start before the install date is flagged as a contradiction', () {
      const wrong = AssetIdentity(
        assetType: 'Split AC',
        installDate: ServiceDate(2026, 6, 1),
        warranty: WarrantyTerms(
          months: 12,
          startDate: ServiceDate(2026, 1, 1),
          source: 'Invoice 9',
          covers: 'whole unit',
        ),
      );
      final verdict = deriveWarranty(wrong, const ServiceDate(2026, 7, 1));
      expect(
        verdict.caveats.any((c) => c.contains('One of the two is wrong')),
        isTrue,
      );
    });

    test('fully-sourced terms carry no caveats', () {
      expect(
        deriveWarranty(identity, const ServiceDate(2026, 3, 10)).caveats,
        isEmpty,
      );
    });
  });
}
