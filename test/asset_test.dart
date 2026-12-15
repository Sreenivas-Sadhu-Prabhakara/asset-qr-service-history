import 'dart:convert';

import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/tag.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  group('asset tags', () {
    test('are the fixed length, from the fixed alphabet', () {
      final random = FixedRandom(<int>[3, 17, 29, 5, 11, 23, 2, 31, 7, 19]);
      final tag = newAssetTag(random);
      expect(tag.length, tagLength);
      expect(isWellFormedTag(tag), isTrue);
      for (final c in tag.split('')) {
        expect(tagAlphabet.contains(c), isTrue, reason: c);
      }
    });

    test('leave out the characters that get misread off a sticker', () {
      for (final c in <String>['I', 'L', 'O', 'U']) {
        expect(tagAlphabet.contains(c), isFalse, reason: c);
      }
      expect(tagAlphabet.length, 32);
    });

    test('are not the same twice from a real random source', () {
      final seen = <String>{for (var i = 0; i < 200; i++) newAssetTag()};
      expect(seen.length, 200);
    });

    test('normalising folds the characters people mistype', () {
      expect(normaliseTag('7k2m9xq4pt'), '7K2M9XQ4PT');
      expect(normaliseTag(' 7K2M-9XQ4-PT '), '7K2M9XQ4PT');
      expect(normaliseTag('IOLU'), '101V'); // I and L fold to 1, O to 0, U to V
      expect(normaliseTag('7K2M9XQ4PI'), '7K2M9XQ4P1');
    });

    test('a well-formed tag is exactly the right length', () {
      expect(isWellFormedTag('7K2M9XQ4PT'), isTrue);
      expect(isWellFormedTag('7K2M9XQ4P'), isFalse);
      expect(isWellFormedTag('7K2M9XQ4PTT'), isFalse);
      expect(
        isWellFormedTag('7K2M9XQ4PI'),
        isFalse,
      ); // I is not in the alphabet
      expect(isWellFormedTag(''), isFalse);
    });

    test('pretty printing groups it and loses nothing', () {
      expect(prettyTag('7K2M9XQ4PT'), '7K2M-9XQ4-PT');
      expect(normaliseTag(prettyTag('7K2M9XQ4PT')), '7K2M9XQ4PT');
    });
  });

  group('reading a scan', () {
    test('takes this app\'s payload and a bare tag', () {
      expect(readScannedTag('AQS1:7K2M9XQ4PT'), '7K2M9XQ4PT');
      expect(readScannedTag('aqs1:7k2m9xq4pt'), '7K2M9XQ4PT');
      expect(readScannedTag('7K2M9XQ4PT'), '7K2M9XQ4PT');
      expect(readScannedTag(' 7K2M-9XQ4-PT '), '7K2M9XQ4PT');
    });

    test('returns null for anything else, so a foreign scan is a miss', () {
      // The dangerous outcome is a scan of something else opening an asset
      // with an empty history, which would read as an asset with no faults.
      for (final raw in <String>[
        '',
        'https://example.com/asset/7K2M9XQ4PT',
        'OTHER:7K2M9XQ4PT',
        '8901234567890', // a product barcode
        '7K2M9XQ4',
        'AQS1:7K2M9XQ4',
        'AQS1:',
      ]) {
        expect(readScannedTag(raw), isNull, reason: raw);
      }
    });
  });

  group('warranty terms', () {
    test('expire a whole number of months after the start', () {
      const terms = WarrantyTerms(
        months: 60,
        startDate: ServiceDate(2024, 4, 18),
      );
      expect(terms.expiresOn, const ServiceDate(2029, 4, 18));
    });

    test('will not read back without a length and a start date', () {
      // Half a term is no term, and no term reads as "no warranty recorded"
      // rather than as something this app made up.
      expect(WarrantyTerms.fromJson(<String, Object?>{'months': 60}), isNull);
      expect(
        WarrantyTerms.fromJson(<String, Object?>{'startDate': '2024-04-18'}),
        isNull,
      );
      expect(
        WarrantyTerms.fromJson(<String, Object?>{
          'months': 0,
          'startDate': '2024-04-18',
        }),
        isNull,
      );
      expect(
        WarrantyTerms.fromJson(<String, Object?>{
          'months': 60,
          'startDate': 'last April',
        }),
        isNull,
      );
      expect(WarrantyTerms.fromJson(null), isNull);
    });
  });

  group('storage round-trip', () {
    test('an entry survives JSON unchanged', () {
      final entry = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.assetRegistered,
        recordedAt: DateTime(2026, 1, 5, 10, 30),
        prevHash: 'genesis',
        identity: fullIdentity,
      );
      final back = AssetEntry.fromJson(
        jsonDecode(jsonEncode(entry.toJson())) as Object?,
      )!;
      expect(back.id, entry.id);
      expect(back.assetTag, entry.assetTag);
      expect(back.kind, entry.kind);
      expect(back.recordedAt.toUtc(), entry.recordedAt.toUtc());
      expect(back.entryHash, entry.entryHash);
      expect(back.canonicalVersion, assetEntryCanonicalV1);
      expect(back.identity!.model, '183V Vectra');
      expect(back.identity!.warranty!.months, 60);
      expect(back.identity!.installDate, const ServiceDate(2024, 4, 18));
    });

    test('a service entry survives JSON unchanged', () {
      final entry = sealedEntry(
        id: 'e-2',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10, 16, 45),
        prevHash: 'abc',
        service: fullService(),
      );
      final back = AssetEntry.fromJson(
        jsonDecode(jsonEncode(entry.toJson())) as Object?,
      )!;
      expect(back.service!.faultFound, contains('Low cooling'));
      expect(back.service!.partsUsed, <String>['Filter mesh x2']);
      expect(back.service!.chargeBasis, ChargeBasis.chargeable);
      expect(back.service!.openIssue, contains('Gas top-up'));
    });

    test('an unreadable row is dropped rather than guessed at', () {
      expect(AssetEntry.fromJson(null), isNull);
      expect(AssetEntry.fromJson(<String, Object?>{}), isNull);
      // A service entry with no visit in it is not a service entry.
      expect(
        AssetEntry.fromJson(<String, Object?>{
          'id': 'e-1',
          'assetTag': '7K2M9XQ4PT',
          'kind': 'service',
          'recordedAt': '2026-03-10T11:15:00Z',
        }),
        isNull,
      );
      // An identity entry with no identity in it is not one either.
      expect(
        AssetEntry.fromJson(<String, Object?>{
          'id': 'e-1',
          'assetTag': '7K2M9XQ4PT',
          'kind': 'asset-registered',
          'recordedAt': '2026-03-10T11:15:00Z',
        }),
        isNull,
      );
    });

    test('an unknown status code reads as silence, never as a clean bill', () {
      expect(Recorded.fromCode('nonsense'), Recorded.notRecorded);
      expect(Recorded.fromCode(null), Recorded.notRecorded);
      expect(Recorded.fromCode('stated-none'), Recorded.statedNone);
      expect(Recorded.fromCode('recorded'), Recorded.recorded);
    });

    test('an unknown charge basis reads as not recorded', () {
      expect(ChargeBasis.fromCode('free'), ChargeBasis.notRecorded);
      expect(
        ChargeBasis.fromCode('warranty'),
        ChargeBasis.claimedUnderWarranty,
      );
    });
  });

  group('lateness', () {
    test('is zero when the visit is written up the same day', () {
      final entry = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10, 18, 30),
        prevHash: 'x',
        service: fullService(on: const ServiceDate(2026, 3, 10)),
      );
      expect(entry.daysLate, 0);
      expect(entry.isLate, isFalse);
    });

    test('counts the days when it is written up later', () {
      final entry = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 14, 9),
        prevHash: 'x',
        service: fullService(on: const ServiceDate(2026, 3, 10)),
      );
      expect(entry.daysLate, 4);
      expect(entry.isLate, isTrue);
    });

    test('an identity entry asserts no day, so it is never late', () {
      final entry = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.assetRegistered,
        recordedAt: DateTime(2026, 3, 14, 9),
        prevHash: 'x',
        identity: fullIdentity,
      );
      expect(entry.assertedDate, isNull);
      expect(entry.isLate, isFalse);
    });
  });

  group('drafts refuse a record that would read as something it is not', () {
    ServiceDraft draft(ServiceRecord service) =>
        ServiceDraft(assetTag: '7K2M9XQ4PT', service: service);

    test('a fault with no description', () {
      final problem = draft(
        const ServiceRecord(
          serviceDate: ServiceDate(2026, 3, 10),
          visitKind: VisitKind.breakdown,
          technician: 'S. Pillai',
          faultStatus: Recorded.recorded,
        ),
      ).blockingProblem;
      expect(problem, contains('does not say what it was'));
    });

    test('"no fault found" with no evidence behind it', () {
      final problem = draft(
        const ServiceRecord(
          serviceDate: ServiceDate(2026, 3, 10),
          visitKind: VisitKind.preventive,
          technician: 'S. Pillai',
          faultStatus: Recorded.statedNone,
        ),
      ).blockingProblem;
      expect(problem, contains('Say what was checked'));
    });

    test('work claimed with nothing written, and none done with no reason', () {
      expect(
        draft(
          const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 10),
            visitKind: VisitKind.breakdown,
            technician: 'S. Pillai',
            workStatus: Recorded.recorded,
          ),
        ).blockingProblem,
        contains('does not say what work'),
      );
      expect(
        draft(
          const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 10),
            visitKind: VisitKind.breakdown,
            technician: 'S. Pillai',
            workStatus: Recorded.statedNone,
          ),
        ).blockingProblem,
        contains('Say why no work was done'),
      );
    });

    test('a visit with nobody\'s name on it', () {
      final problem = draft(
        const ServiceRecord(
          serviceDate: ServiceDate(2026, 3, 10),
          visitKind: VisitKind.inspection,
        ),
      ).blockingProblem;
      expect(problem, contains('name of whoever did the work'));
    });

    test('a correction with no reason', () {
      final problem = ServiceDraft(
        assetTag: '7K2M9XQ4PT',
        service: fullService(),
        supersedesId: 'e-2',
      ).blockingProblem;
      expect(problem, contains('what was wrong'));
    });

    test('silence on both counts is allowed, because it is honest', () {
      // Not recording a fault is permitted; the history then says NOT
      // RECORDED in those words. What is not permitted is a blank that reads
      // as a clean bill.
      expect(
        draft(
          const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 10),
            visitKind: VisitKind.inspection,
            technician: 'S. Pillai',
          ),
        ).blockingProblem,
        isNull,
      );
    });

    test('an asset with no type', () {
      expect(
        const IdentityDraft(
          identity: AssetIdentity(assetType: '  '),
        ).blockingProblem,
        contains('what it is'),
      );
      expect(
        const IdentityDraft(
          identity: AssetIdentity(assetType: 'Split AC 1.5 TR'),
        ).blockingProblem,
        isNull,
      );
    });
  });
}
