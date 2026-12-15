import 'package:assetqr/data/asset_repository.dart';
import 'package:assetqr/data/asset_store.dart';
import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/register.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

/// The write path is the only door into the register, so these tests are about
/// what it refuses as much as what it accepts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AssetStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = AssetStore(AssetRepository(await SharedPreferences.getInstance()));
  });

  tearDown(() => store.dispose());

  Future<String> registerOne() async {
    final outcome = await store.registerAsset(
      const IdentityDraft(identity: fullIdentity, recordedBy: 'A. Technician'),
    );
    expect(outcome.wasWritten, isTrue, reason: outcome.refusedBecause);
    return outcome.entry!.assetTag;
  }

  ServiceDraft visitDraft(
    String tag, {
    ServiceDate? on,
    String? supersedes,
    String reason = '',
    String? resolves,
    String resolutionNote = '',
    String openIssue = '',
  }) => ServiceDraft(
    assetTag: tag,
    recordedBy: 'A. Technician',
    supersedesId: supersedes,
    supersedeReason: reason,
    service: fullService(
      on: on ?? ServiceDate.from(DateTime.now()),
      openIssue: openIssue,
      resolves: resolves,
      resolutionNote: resolutionNote,
    ),
  );

  group('registering an asset', () {
    test('issues an opaque tag and writes one entry', () async {
      final tag = await registerOne();
      expect(isWellFormedTag(tag), isTrue);
      expect(store.register.entries.length, 1);
      expect(store.register.entries.single.kind, EntryKind.assetRegistered);
      expect(store.register.knowsTag(tag), isTrue);
      expect(store.verify().status, ChainStatus.intact);
    });

    test('two assets get different tags', () async {
      final a = await registerOne();
      final b = await registerOne();
      expect(a, isNot(b));
      expect(store.register.assetTags.length, 2);
    });

    test('never reissues a tag the register already holds', () async {
      // A fixed random source would hand out the same tag twice; the store has
      // to notice rather than merge two assets' histories under one sticker.
      final fixed = AssetStore(
        AssetRepository(await SharedPreferences.getInstance()),
        random: FixedRandom(<int>[5]),
      );
      addTearDown(fixed.dispose);
      final first = await fixed.registerAsset(
        const IdentityDraft(identity: fullIdentity),
      );
      expect(first.wasWritten, isTrue);
      final second = await fixed.registerAsset(
        const IdentityDraft(identity: fullIdentity),
      );
      expect(second.wasWritten, isFalse);
      expect(second.refusedBecause, contains('already in this register'));
      expect(fixed.register.entries.length, 1);
    });

    test('refuses an asset that does not say what it is', () async {
      final outcome = await store.registerAsset(
        const IdentityDraft(identity: AssetIdentity(assetType: '  ')),
      );
      expect(outcome.wasWritten, isFalse);
      expect(store.register.entries, isEmpty);
    });

    test('the recording time comes from the device clock', () async {
      final before = DateTime.now();
      final tag = await registerOne();
      final after = DateTime.now();
      final entry = store.register.entriesFor(tag).single;
      expect(
        entry.recordedAt.isBefore(before.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(
        entry.recordedAt.isAfter(after.add(const Duration(seconds: 1))),
        isFalse,
      );
    });
  });

  group('logging a visit', () {
    test('appends against a tag the register knows', () async {
      final tag = await registerOne();
      final outcome = await store.logService(visitDraft(tag));
      expect(outcome.wasWritten, isTrue, reason: outcome.refusedBecause);
      expect(outcome.isSafe, isTrue);
      expect(store.register.entries.length, 2);
      expect(store.verify().status, ChainStatus.intact);
      expect(store.view(tag)!.hasNoRecordedHistory, isFalse);
    });

    test('refuses a tag the register has never seen', () async {
      // A mis-scan must never create a brand new asset with no history.
      final outcome = await store.logService(visitDraft('ZZZZZZZZZZ'));
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('never registered'));
      expect(store.register.entries, isEmpty);
    });

    test('refuses a visit dated in the future', () async {
      final tag = await registerOne();
      final tomorrow = ServiceDate.from(
        DateTime.now().add(const Duration(days: 1)),
      );
      final outcome = await store.logService(visitDraft(tag, on: tomorrow));
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('later than today'));
    });

    test('accepts a visit written up late and marks it late', () async {
      // Writing up yesterday's visit is honest and allowed. Pretending it was
      // written on the day is not, so the entry carries the gap.
      final tag = await registerOne();
      final fiveDaysAgo = ServiceDate.from(
        DateTime.now().subtract(const Duration(days: 5)),
      );
      final outcome = await store.logService(visitDraft(tag, on: fiveDaysAgo));
      expect(outcome.wasWritten, isTrue);
      expect(outcome.entry!.isLate, isTrue);
      expect(outcome.entry!.daysLate, 5);
    });

    test('refuses a visit with nobody\'s name on it', () async {
      final tag = await registerOne();
      final outcome = await store.logService(
        ServiceDraft(
          assetTag: tag,
          service: ServiceRecord(
            serviceDate: ServiceDate.from(DateTime.now()),
            visitKind: VisitKind.inspection,
          ),
        ),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('name of whoever did the work'));
    });
  });

  group('append-only', () {
    test(
      'a correction appends and leaves the original standing in place',
      () async {
        final tag = await registerOne();
        final first = await store.logService(
          visitDraft(tag, openIssue: 'Gas top-up needed'),
        );
        final correction = await store.logService(
          visitDraft(
            tag,
            supersedes: first.entry!.id,
            reason: 'I logged the wrong fault, it was the capacitor',
          ),
        );
        expect(
          correction.wasWritten,
          isTrue,
          reason: correction.refusedBecause,
        );
        expect(store.register.entries.length, 3);
        final view = store.view(tag)!;
        expect(view.standingVisits.length, 1);
        expect(view.standingVisits.single.id, correction.entry!.id);
        expect(view.correctedVisits.single.id, first.entry!.id);
        expect(store.verify().status, ChainStatus.intact);
      },
    );

    test('a correction with no reason is refused', () async {
      final tag = await registerOne();
      final first = await store.logService(visitDraft(tag));
      final outcome = await store.logService(
        visitDraft(tag, supersedes: first.entry!.id),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('what was wrong'));
    });

    test('correcting an entry that was already corrected is refused', () async {
      final tag = await registerOne();
      final first = await store.logService(visitDraft(tag));
      await store.logService(
        visitDraft(tag, supersedes: first.entry!.id, reason: 'wrong fault'),
      );
      final again = await store.logService(
        visitDraft(tag, supersedes: first.entry!.id, reason: 'wrong again'),
      );
      expect(again.wasWritten, isFalse);
      expect(again.refusedBecause, contains('already been corrected'));
    });

    test('correcting a visit on another asset is refused', () async {
      final a = await registerOne();
      final b = await registerOne();
      final onA = await store.logService(visitDraft(a));
      final outcome = await store.logService(
        visitDraft(b, supersedes: onA.entry!.id, reason: 'mixed them up'),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('not in this asset'));
    });

    test('correcting the asset details appends a new statement', () async {
      final tag = await registerOne();
      final view = store.view(tag)!;
      final outcome = await store.reviseIdentity(
        tag,
        IdentityDraft(
          identity: fullIdentity.copyWith(serialNumber: 'VLT9931548'),
          supersedesId: view.identityEntryId,
          supersedeReason: 'the last digit was misread off the plate',
        ),
      );
      expect(outcome.wasWritten, isTrue, reason: outcome.refusedBecause);
      expect(store.register.entries.length, 2);
      final after = store.view(tag)!;
      expect(after.identity!.serialNumber, 'VLT9931548');
      expect(after.identityRevisions, 1);
      expect(store.verify().status, ChainStatus.intact);
    });

    test('a revision that names the wrong statement is refused', () async {
      final tag = await registerOne();
      final outcome = await store.reviseIdentity(
        tag,
        IdentityDraft(
          identity: fullIdentity,
          supersedesId: 'e-nonexistent',
          supersedeReason: 'because',
        ),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('currently stands'));
    });

    test('a revision that names nothing is refused', () async {
      final tag = await registerOne();
      final outcome = await store.reviseIdentity(
        tag,
        const IdentityDraft(identity: fullIdentity),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('name the record it replaces'));
    });
  });

  group('closing an open issue', () {
    test('works when the issue is open, and needs a note', () async {
      final tag = await registerOne();
      final raised = await store.logService(
        visitDraft(tag, openIssue: 'Gas top-up needed, cylinder not carried'),
      );
      expect(store.view(tag)!.openIssues.length, 1);

      final noNote = await store.logService(
        visitDraft(tag, resolves: raised.entry!.id),
      );
      expect(noNote.wasWritten, isFalse);
      expect(noNote.refusedBecause, contains('what was done about it'));

      final closed = await store.logService(
        visitDraft(
          tag,
          resolves: raised.entry!.id,
          resolutionNote: 'Topped up 400 g R-32, leak test clear',
        ),
      );
      expect(closed.wasWritten, isTrue, reason: closed.refusedBecause);
      expect(store.view(tag)!.openIssues, isEmpty);
    });

    test('closing an issue that is not open is refused', () async {
      final tag = await registerOne();
      final visit = await store.logService(visitDraft(tag));
      final outcome = await store.logService(
        visitDraft(
          tag,
          resolves: visit.entry!.id,
          resolutionNote: 'nothing to do',
        ),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('not open on this asset'));
    });
  });

  group('storage', () {
    test('the register comes back after the app is reopened', () async {
      final tag = await registerOne();
      await store.logService(visitDraft(tag));
      final reopened = AssetStore(
        AssetRepository(await SharedPreferences.getInstance()),
      );
      addTearDown(reopened.dispose);
      expect(reopened.register.entries.length, 2);
      expect(reopened.verify().status, ChainStatus.intact);
      expect(reopened.view(tag)!.identity!.model, '183V Vectra');
    });

    test(
      'a device with no storage says so and loses nothing quietly',
      () async {
        final volatile = AssetStore(AssetRepository.unavailable());
        addTearDown(volatile.dispose);
        expect(volatile.isPersistent, isFalse);
        final outcome = await volatile.registerAsset(
          const IdentityDraft(identity: fullIdentity),
        );
        expect(outcome.wasWritten, isTrue);
        expect(outcome.isSafe, isFalse);
        expect(outcome.storageProblem, contains('only in memory'));
      },
    );

    test('a register that will not parse blocks writing', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetRepository.storageKey: '{not json',
      });
      final damaged = AssetStore(
        AssetRepository(await SharedPreferences.getInstance()),
      );
      addTearDown(damaged.dispose);
      expect(damaged.loadProblem, isNotNull);
      final outcome = await damaged.registerAsset(
        const IdentityDraft(identity: fullIdentity),
      );
      expect(outcome.wasWritten, isFalse);
      expect(outcome.refusedBecause, contains('would not parse'));
    });

    test('deleting everything empties the register', () async {
      final tag = await registerOne();
      await store.logService(visitDraft(tag));
      await store.deleteEverything();
      expect(store.register.entries, isEmpty);
      expect(store.register.knowsTag(tag), isFalse);
      expect(store.verify().status, ChainStatus.empty);
    });
  });

  test('the firm name is not part of the chain', () async {
    final tag = await registerOne();
    final headBefore = store.register.headHash;
    await store.setFirmName('Dakshin Mechanical Works');
    expect(store.register.headHash, headBefore);
    expect(store.register.firmName, 'Dakshin Mechanical Works');
    expect(store.verify().status, ChainStatus.intact);
    expect(store.view(tag), isNotNull);
  });
}
