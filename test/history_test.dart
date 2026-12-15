import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/history.dart';
import 'package:assetqr/domain/register.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The distinction this tool exists for: an empty history is a prompt to
/// investigate, never reassurance.
void main() {
  const tag = '7K2M9XQ4PT';
  const today = ServiceDate(2026, 4, 1);

  Register registered({AssetIdentity identity = fullIdentity}) =>
      Register.empty.appended(
        sealedEntry(
          id: 'e-1',
          assetTag: tag,
          kind: EntryKind.assetRegistered,
          recordedAt: DateTime(2026, 1, 5, 10, 30),
          prevHash: chainGenesis,
          identity: identity,
        ),
      );

  Register withVisit(
    Register base,
    String id,
    ServiceRecord service, {
    DateTime? recordedAt,
    String? supersedesId,
    String supersedeReason = '',
  }) => base.appended(
    sealedEntry(
      id: id,
      assetTag: tag,
      kind: EntryKind.service,
      recordedAt:
          recordedAt ??
          DateTime(
            service.serviceDate.year,
            service.serviceDate.month,
            service.serviceDate.day,
            17,
          ),
      prevHash: base.headHash,
      service: service,
      supersedesId: supersedesId,
      supersedeReason: supersedeReason,
    ),
  );

  group('an unknown tag', () {
    test('is a miss, not an asset with an empty history', () {
      final register = registered();
      expect(register.knowsTag(tag), isTrue);
      expect(register.knowsTag('ZZZZZZZZZZ'), isFalse);
      expect(AssetView.of(register, 'ZZZZZZZZZZ'), isNull);
    });
  });

  group('no service history recorded', () {
    test('is not a record that the asset has had no faults', () {
      final view = AssetView.of(registered(), tag)!;
      expect(view.historyState, HistoryState.noneRecorded);
      expect(view.hasNoRecordedHistory, isTrue);
      expect(view.standingVisits, isEmpty);
      expect(view.lastVisit, isNull);
      expect(view.recordedFaultCount, 0);

      final findings = findingsFor(view, today);
      final severe = findings.where((f) => f.level == FindingLevel.severe);
      expect(severe.map((f) => f.text), contains(emptyHistoryMeaning));
      expect(emptyHistoryMeaning, contains('NOT a record'));
      expect(emptyHistoryMeaning, contains('no faults'));
      expect(
        emptyHistoryMeaning,
        contains('Ask before you treat it as healthy'),
      );
    });

    test('zero recorded faults is never reported as a clean asset', () {
      final view = AssetView.of(registered(), tag)!;
      // The count exists, but the state is what a reader is shown first, and
      // nothing in the findings reads as reassurance.
      final findings = findingsFor(view, today).map((f) => f.text).join(' ');
      expect(findings.toLowerCase(), isNot(contains('no faults found')));
      expect(findings.toLowerCase(), isNot(contains('all clear')));
      expect(findings, contains('NOT a record'));
    });
  });

  group('the three fault states stay apart', () {
    test(
      'silence, a stated absence and a recorded fault are counted apart',
      () {
        var register = registered();
        register = withVisit(
          register,
          'e-2',
          fullService(on: const ServiceDate(2026, 2, 1), openIssue: ''),
        );
        register = withVisit(
          register,
          'e-3',
          fullService(
            on: const ServiceDate(2026, 2, 15),
            faultStatus: Recorded.statedNone,
            openIssue: '',
          ),
        );
        register = withVisit(
          register,
          'e-4',
          const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 1),
            visitKind: VisitKind.inspection,
            technician: 'S. Pillai',
          ),
        );
        final view = AssetView.of(register, tag)!;
        expect(view.standingVisits.length, 3);
        expect(view.recordedFaultCount, 1);
        expect(view.statedNoFaultCount, 1);
        expect(view.faultNotRecordedCount, 1);

        final findings = findingsFor(view, today).map((f) => f.text).join('\n');
        expect(findings, contains('did not record whether a fault was found'));
        expect(findings, contains('That is silence, not a clean bill'));
      },
    );
  });

  group('open issues', () {
    test('are derived by replay, not stored', () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        fullService(
          on: const ServiceDate(2026, 2, 1),
          openIssue: 'Gas top-up needed, cylinder not carried',
        ),
      );
      final view = AssetView.of(register, tag)!;
      expect(view.openIssues.length, 1);
      expect(view.openIssues.single.entryId, 'e-2');
      expect(view.openIssues.single.text, contains('Gas top-up'));
      expect(
        view.openIssues.single.ageInDays(today),
        const ServiceDate(2026, 2, 1).daysUntil(today),
      );
      expect(
        findingsFor(view, today).first.text,
        contains('OPEN from the visit of 1 Feb 2026'),
      );
    });

    test('close only when a later visit names the entry that raised them', () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        fullService(on: const ServiceDate(2026, 2, 1), openIssue: 'Gas top-up'),
      );
      // A later visit that says nothing about it leaves it open.
      register = withVisit(
        register,
        'e-3',
        fullService(on: const ServiceDate(2026, 2, 20), openIssue: ''),
      );
      expect(AssetView.of(register, tag)!.openIssues.length, 1);

      register = withVisit(
        register,
        'e-4',
        fullService(
          on: const ServiceDate(2026, 3, 1),
          openIssue: '',
          resolves: 'e-2',
          resolutionNote: 'Topped up 400 g R-32, leak test clear',
        ),
      );
      expect(AssetView.of(register, tag)!.openIssues, isEmpty);
    });

    test('a correction replaces the issue the original raised', () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        fullService(on: const ServiceDate(2026, 2, 1), openIssue: 'Gas top-up'),
      );
      register = withVisit(
        register,
        'e-3',
        fullService(on: const ServiceDate(2026, 2, 1), openIssue: ''),
        supersedesId: 'e-2',
        supersedeReason: 'the gas was topped up on the day, I wrote it wrong',
      );
      final view = AssetView.of(register, tag)!;
      expect(view.openIssues, isEmpty);
      expect(view.standingVisits.length, 1);
      expect(view.correctedVisits.length, 1);
      expect(view.correctedVisits.single.id, 'e-2');
      expect(
        findingsFor(view, today).map((f) => f.text).join(),
        contains('were later corrected'),
      );
    });
  });

  group('identity', () {
    test('is the statement that currently stands, replayed', () {
      var register = registered();
      register = register.appended(
        sealedEntry(
          id: 'e-2',
          assetTag: tag,
          kind: EntryKind.identityRevised,
          recordedAt: DateTime(2026, 2, 1, 12),
          prevHash: register.headHash,
          identity: fullIdentity.copyWith(model: '183V Vectra Plus'),
          supersedesId: 'e-1',
          supersedeReason: 'the rating plate says Plus',
        ),
      );
      final view = AssetView.of(register, tag)!;
      expect(view.identity!.model, '183V Vectra Plus');
      expect(view.identityEntryId, 'e-2');
      expect(view.identityRevisions, 1);
      expect(view.registeredAt, DateTime(2026, 1, 5, 10, 30));
      expect(
        findingsFor(view, today).map((f) => f.text).join(),
        contains('corrected 1 time(s)'),
      );
    });
  });

  group('findings', () {
    test('flag a warranty claim the recorded terms do not support', () {
      const expiredWarranty = AssetIdentity(
        assetType: 'Split AC 1.5 TR',
        serialNumber: 'VLT9931547',
        installDate: ServiceDate(2019, 1, 1),
        warranty: WarrantyTerms(
          months: 12,
          startDate: ServiceDate(2019, 1, 1),
          source: 'Invoice 1',
          covers: 'whole unit',
        ),
      );
      var register = registered(identity: expiredWarranty);
      register = withVisit(
        register,
        'e-2',
        fullService(
          on: const ServiceDate(2026, 3, 1),
          openIssue: '',
          chargeBasis: ChargeBasis.claimedUnderWarranty,
        ),
      );
      final view = AssetView.of(register, tag)!;
      final text = findingsFor(view, today).map((f) => f.text).join('\n');
      expect(text, contains('logged as under warranty'));
      expect(text, contains('the recorded term ended 1 Jan 2020'));
    });

    test('flag a warranty claim on an asset with no recorded terms', () {
      const bare = AssetIdentity(
        assetType: 'Split AC 1.5 TR',
        serialNumber: 'VLT9931547',
        installDate: ServiceDate(2024, 1, 1),
      );
      var register = registered(identity: bare);
      register = withVisit(
        register,
        'e-2',
        fullService(
          on: const ServiceDate(2026, 3, 1),
          openIssue: '',
          chargeBasis: ChargeBasis.claimedUnderWarranty,
        ),
      );
      final text = findingsFor(
        AssetView.of(register, tag)!,
        today,
      ).map((f) => f.text).join('\n');
      expect(text, contains('no warranty terms are recorded'));
    });

    test('flag a fault with no work after it', () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        const ServiceRecord(
          serviceDate: ServiceDate(2026, 3, 1),
          visitKind: VisitKind.breakdown,
          technician: 'S. Pillai',
          faultStatus: Recorded.recorded,
          faultFound: 'Compressor not starting, humming on contactor pull-in',
        ),
      );
      final text = findingsFor(
        AssetView.of(register, tag)!,
        today,
      ).map((f) => f.text).join('\n');
      expect(text, contains('recorded a fault and no work'));
      expect(text, contains('Nothing says it was put right'));
    });

    test('flag a missing serial number and a missing install date', () {
      const bare = AssetIdentity(assetType: 'Split AC 1.5 TR');
      final text = findingsFor(
        AssetView.of(registered(identity: bare), tag)!,
        today,
      ).map((f) => f.text).join('\n');
      expect(text, contains('No serial number recorded'));
      expect(text, contains('No install date recorded'));
    });

    test('flag visits written up days after the visit', () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        fullService(on: const ServiceDate(2026, 3, 1), openIssue: ''),
        recordedAt: DateTime(2026, 3, 9, 10),
      );
      final view = AssetView.of(register, tag)!;
      expect(view.lateVisits.length, 1);
      expect(view.lateVisits.single.daysLate, 8);
      expect(
        findingsFor(view, today).map((f) => f.text).join(),
        contains('written up on a later day'),
      );
    });

    test('come back worst first', () {
      final view = AssetView.of(registered(), tag)!;
      final levels = findingsFor(
        view,
        today,
      ).map((f) => f.level.index).toList();
      final sorted = List<int>.of(levels)..sort();
      expect(levels, sorted);
    });
  });

  test(
    'visits read newest first on screen but stay in filing order inside',
    () {
      var register = registered();
      register = withVisit(
        register,
        'e-2',
        fullService(on: const ServiceDate(2026, 2, 1), openIssue: ''),
      );
      register = withVisit(
        register,
        'e-3',
        fullService(on: const ServiceDate(2026, 3, 1), openIssue: ''),
      );
      final view = AssetView.of(register, tag)!;
      expect(view.standingVisits.map((e) => e.id).toList(), <String>[
        'e-2',
        'e-3',
      ]);
      expect(view.visitsNewestFirst.map((e) => e.id).toList(), <String>[
        'e-3',
        'e-2',
      ]);
      expect(view.lastVisit!.id, 'e-3');
    },
  );
}
