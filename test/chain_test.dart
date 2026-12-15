import 'dart:convert';

import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/register.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The chain is the thing a warranty claim or a dispute rests on, so these
/// tests mutate a **serialised** entry and read it back, which is what somebody
/// tampering with the stored document would actually do.
void main() {
  /// Round-trips a register through its stored JSON with one edit applied to
  /// the raw map, the way an editor on the stored file would.
  Register storedThen(
    Register register,
    void Function(List<dynamic> entries) edit,
  ) {
    final raw =
        jsonDecode(jsonEncode(register.toJson())) as Map<String, dynamic>;
    edit(raw['entries'] as List<dynamic>);
    return Register.fromJson(raw);
  }

  test('an empty register is neither intact nor broken', () {
    final result = verifyRegisterChain(Register.empty);
    expect(result.status, ChainStatus.empty);
    expect(result.isIntact, isFalse);
    expect(result.needsAttention, isFalse);
    expect(result.headHash, chainGenesis);
    expect(result.headline, contains('Nothing recorded yet'));
  });

  test('a register written through the helpers verifies', () {
    final register = registerWithHistory(visits: 3);
    final result = verifyRegisterChain(register);
    expect(result.status, ChainStatus.intact, reason: result.headline);
    expect(result.entryCount, 4);
    expect(result.headHash, register.entries.last.entryHash);
    expect(result.headline, contains('Chain intact across 4 entries'));
  });

  test(
    'the first entry points at the tagged genesis, not at an empty string',
    () {
      final register = registerWithHistory(visits: 1);
      expect(register.entries.first.prevHash, chainGenesis);
      expect(chainGenesis, isNot(''));
    },
  );

  test('changing a stored visit breaks the chain at that entry', () {
    final register = registerWithHistory(visits: 3);
    final tampered = storedThen(register, (entries) {
      final target = entries[2] as Map<String, dynamic>;
      (target['service'] as Map<String, dynamic>)['faultFound'] =
          'Nothing wrong, customer satisfied';
    });

    final result = verifyRegisterChain(tampered);
    expect(result.status, ChainStatus.broken);
    expect(result.brokenIndex, 2);
    expect(result.brokenId, 'e-3');
    expect(result.brokenTag, '7K2M9XQ4PT');
    expect(result.reason, contains('changed after it was written'));
    expect(result.headline, contains('CHAIN BROKEN at entry 3 of 4'));
  });

  test('changing the asset details breaks it too', () {
    final register = registerWithHistory(visits: 1);
    final tampered = storedThen(register, (entries) {
      final target = entries[0] as Map<String, dynamic>;
      (target['identity'] as Map<String, dynamic>)['serialNumber'] =
          'VLT0000000';
    });
    final result = verifyRegisterChain(tampered);
    expect(result.status, ChainStatus.broken);
    expect(result.brokenIndex, 0);
  });

  test('changing the warranty terms breaks it', () {
    // The figures a verdict is derived from are inside the hash, so nobody can
    // quietly stretch a warranty after a claim is refused.
    final register = registerWithHistory(visits: 1);
    final tampered = storedThen(register, (entries) {
      final identity =
          (entries[0] as Map<String, dynamic>)['identity']
              as Map<String, dynamic>;
      (identity['warranty'] as Map<String, dynamic>)['months'] = 120;
    });
    expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
  });

  test('changing the recording time breaks it', () {
    final register = registerWithHistory(visits: 2);
    final tampered = storedThen(register, (entries) {
      (entries[1] as Map<String, dynamic>)['recordedAt'] = DateTime.utc(
        2026,
        3,
        10,
        9,
      ).toIso8601String();
    });
    expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    expect(verifyRegisterChain(tampered).brokenIndex, 1);
  });

  test('removing an entry from the middle breaks it at the next one', () {
    final register = registerWithHistory(visits: 3);
    final shortened = storedThen(register, (entries) => entries.removeAt(1));
    final result = verifyRegisterChain(shortened);
    expect(result.status, ChainStatus.broken);
    expect(result.brokenIndex, 1);
    expect(result.reason, contains('removed, inserted or moved'));
  });

  test('reordering two entries breaks it', () {
    final register = registerWithHistory(visits: 3);
    final swapped = storedThen(register, (entries) {
      final a = entries[1];
      entries[1] = entries[2];
      entries[2] = a;
    });
    expect(verifyRegisterChain(swapped).status, ChainStatus.broken);
  });

  test(
    'an entry that will not parse is dropped, and the chain then breaks',
    () {
      // A dropped row must never leave a register that looks intact.
      final register = registerWithHistory(visits: 3);
      final damaged = storedThen(register, (entries) {
        (entries[1] as Map<String, dynamic>).remove('service');
      });
      expect(damaged.entries.length, 3);
      expect(verifyRegisterChain(damaged).status, ChainStatus.broken);
    },
  );

  test('recomputing the altered entry\'s own hash breaks the one after it', () {
    // The realistic attack: change a visit, then recompute its hash so it is
    // self-consistent. The next entry still points at the old hash.
    final register = registerWithHistory(visits: 3);
    final entries = register.entries;
    final rewritten = AssetEntry(
      id: entries[1].id,
      assetTag: entries[1].assetTag,
      kind: entries[1].kind,
      recordedAt: entries[1].recordedAt,
      prevHash: entries[1].prevHash,
      entryHash: '',
      service: ServiceRecord(
        serviceDate: entries[1].service!.serviceDate,
        visitKind: entries[1].service!.visitKind,
        technician: entries[1].service!.technician,
        faultStatus: Recorded.statedNone,
        faultNilReason: 'Everything checked out fine',
        workStatus: Recorded.statedNone,
        workNilReason: 'nothing needed',
      ),
      recordedBy: entries[1].recordedBy,
    );
    final resealed = sealedEntry(
      id: rewritten.id,
      assetTag: rewritten.assetTag,
      kind: rewritten.kind,
      recordedAt: rewritten.recordedAt,
      prevHash: rewritten.prevHash,
      service: rewritten.service,
      recordedBy: rewritten.recordedBy,
    );
    final forged = Register(
      firmName: register.firmName,
      entries: <AssetEntry>[entries[0], resealed, entries[2], entries[3]],
    );

    final result = verifyRegisterChain(forged);
    expect(result.status, ChainStatus.broken);
    expect(result.brokenIndex, 2, reason: 'the entry after the forged one');
    expect(result.reason, contains('removed, inserted or moved'));
  });

  group('the version tag', () {
    test('an unknown canonical form is unverifiable, never intact', () {
      final register = registerWithHistory(visits: 2);
      final future = storedThen(register, (entries) {
        (entries[1] as Map<String, dynamic>)['canonicalVersion'] =
            'assetqr-entry-v2';
      });
      final result = verifyRegisterChain(future);
      expect(result.status, ChainStatus.unverifiable);
      expect(result.isIntact, isFalse);
      expect(result.needsAttention, isTrue);
      expect(result.brokenIndex, 1);
      expect(result.headline, contains('CANNOT BE VERIFIED'));
    });

    test('hashing refuses a form this build does not know', () {
      final entry = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10),
        prevHash: chainGenesis,
        service: fullService(),
      );
      final relabelled = AssetEntry(
        id: entry.id,
        assetTag: entry.assetTag,
        kind: entry.kind,
        recordedAt: entry.recordedAt,
        canonicalVersion: 'assetqr-entry-v9',
        prevHash: entry.prevHash,
        entryHash: entry.entryHash,
        service: entry.service,
      );
      expect(
        () => hashForEntry(relabelled, chainGenesis),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('the tag is part of what is hashed', () {
      final a = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10),
        prevHash: chainGenesis,
        service: fullService(),
      );
      final b = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PV',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10),
        prevHash: chainGenesis,
        service: fullService(),
      );
      expect(a.entryHash, isNot(b.entryHash));
    });
  });

  test(
    'the canonical form separates fields that could otherwise run together',
    () {
      // Length-prefixed fields: "ab" + "c" must not hash the same as "a" + "bc".
      ServiceRecord withNotes(String technician, String notes) => ServiceRecord(
        serviceDate: const ServiceDate(2026, 3, 10),
        visitKind: VisitKind.breakdown,
        technician: technician,
        notes: notes,
      );
      final a = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10),
        prevHash: chainGenesis,
        service: withNotes('ab', 'c'),
      );
      final b = sealedEntry(
        id: 'e-1',
        assetTag: '7K2M9XQ4PT',
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10),
        prevHash: chainGenesis,
        service: withNotes('a', 'bc'),
      );
      expect(a.entryHash, isNot(b.entryHash));
    },
  );

  test('the head hash changes whenever anything is appended', () {
    final one = registerWithHistory(visits: 1);
    final two = registerWithHistory(visits: 2);
    expect(one.headHash, isNot(two.headHash));
    expect(one.headHash, isNot(chainGenesis));
  });

  test('a short hash is printable and the full one is still there', () {
    final register = registerWithHistory(visits: 1);
    expect(shortHash(register.headHash).length, 12);
    expect(register.headHash.length, 64);
    expect(shortHash('abc'), 'abc');
  });
}
