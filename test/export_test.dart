import 'dart:convert';

import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/export.dart';
import 'package:assetqr/domain/history.dart';
import 'package:assetqr/domain/register.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  const tag = '7K2M9XQ4PT';
  const today = ServiceDate(2026, 4, 1);

  /// The receipt is wrapped to 78 columns for a plain-text reader, so a
  /// sentence can straddle a line break. Matching is done on the collapsed
  /// text; the wrapping itself is checked by the line-length test below.
  String flat(String text) => text.replaceAll(RegExp(r'\s+'), ' ');

  group('CSV', () {
    test('has one row per entry plus a header, in filing order', () {
      final register = registerWithHistory(visits: 3);
      final rows = registerCsv(register).trim().split('\r\n');
      expect(rows.length, 5);
      expect(rows.first, startsWith('serial,asset_tag,entry_kind'));
      expect(rows[1], contains('asset-registered'));
      expect(rows[2], contains('service'));
      expect(rows[4], contains('4,$tag,service'));
    });

    test('carries the chain columns so a sheet can be re-verified', () {
      final register = registerWithHistory(visits: 1);
      final csv = registerCsv(register);
      expect(csv, contains('prev_hash,entry_hash,canonical_form'));
      expect(csv, contains(register.entries.last.entryHash));
      expect(csv, contains(assetEntryCanonicalV1));
    });

    test('quotes a value that holds a comma, a quote or a newline', () {
      final register = Register.empty.appended(
        sealedEntry(
          id: 'e-1',
          assetTag: tag,
          kind: EntryKind.service,
          recordedAt: DateTime(2026, 3, 10, 17),
          prevHash: chainGenesis,
          service: const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 10),
            visitKind: VisitKind.breakdown,
            technician: 'S. Pillai',
            faultStatus: Recorded.recorded,
            faultFound: 'Low cooling, "gas short", per customer',
            workStatus: Recorded.recorded,
            workDone: 'Line 1\nLine 2',
          ),
        ),
      );
      final csv = registerCsv(register);
      expect(csv, contains('"Low cooling, ""gas short"", per customer"'));
      expect(csv, contains('"Line 1\nLine 2"'));
    });

    test('marks a corrected entry as superseded', () {
      var register = registerWithHistory(visits: 1);
      register = register.appended(
        sealedEntry(
          id: 'e-3',
          assetTag: tag,
          kind: EntryKind.service,
          recordedAt: DateTime(2026, 3, 12, 9),
          prevHash: register.headHash,
          service: fullService(on: const ServiceDate(2026, 3, 10)),
          supersedesId: 'e-2',
          supersedeReason: 'wrong fault logged',
        ),
      );
      final rows = registerCsv(register).trim().split('\r\n');
      expect(rows[2], contains(',yes,'));
      expect(rows[3], contains('wrong fault logged'));
    });

    test('records how many days after the visit each entry was written', () {
      var register = Register.empty.appended(
        sealedEntry(
          id: 'e-1',
          assetTag: tag,
          kind: EntryKind.assetRegistered,
          recordedAt: DateTime(2026, 1, 5),
          prevHash: chainGenesis,
          identity: fullIdentity,
        ),
      );
      register = register.appended(
        sealedEntry(
          id: 'e-2',
          assetTag: tag,
          kind: EntryKind.service,
          recordedAt: DateTime(2026, 3, 18, 9),
          prevHash: register.headHash,
          service: fullService(on: const ServiceDate(2026, 3, 10)),
        ),
      );
      expect(registerCsv(register), contains(',8,'));
    });
  });

  group('JSON backup', () {
    test('round-trips to an identical register', () {
      final register = registerWithHistory(visits: 3);
      final back = Register.fromJson(
        jsonDecode(backupJson(register)) as Object?,
      );
      expect(back.entries.length, register.entries.length);
      expect(back.headHash, register.headHash);
      expect(back.firmName, register.firmName);
      expect(verifyRegisterChain(back).status, ChainStatus.intact);
    });
  });

  group('the customer receipt', () {
    test('says in words that an empty history is not a clean asset', () {
      final register = registerWithHistory(visits: 0);
      final view = AssetView.of(register, tag)!;
      final text = serviceReceiptText(
        register,
        view,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(flat(text), contains('NO SERVICE HISTORY RECORDED'));
      expect(
        flat(text),
        contains('NOT a record that this asset has had no faults'),
      );
    });

    test('shows the warranty verdict with the figures behind it', () {
      final register = registerWithHistory(visits: 1);
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(text, contains('Within the recorded warranty term on 1 Apr 2026'));
      expect(text, contains('Term entered: 5 years (60 months)'));
      expect(text, contains('Taken from: Invoice VLT-4471'));
      expect(text, contains('Stated cover: compressor only'));
    });

    test('says "no warranty recorded" rather than implying it lapsed', () {
      final register = registerWithHistory(
        visits: 1,
        identity: const AssetIdentity(assetType: 'Split AC 1.5 TR'),
      );
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(flat(text), contains('NO WARRANTY RECORDED'));
      expect(flat(text), contains('NOT a record that the warranty has lapsed'));
      expect(text.toLowerCase(), isNot(contains('warranty expired')));
    });

    test('renders each of the three fault states in its own words', () {
      var register = registerWithHistory(visits: 0);
      register = register.appended(
        sealedEntry(
          id: 'e-2',
          assetTag: tag,
          kind: EntryKind.service,
          recordedAt: DateTime(2026, 3, 1, 17),
          prevHash: register.headHash,
          service: const ServiceRecord(
            serviceDate: ServiceDate(2026, 3, 1),
            visitKind: VisitKind.inspection,
            technician: 'S. Pillai',
          ),
        ),
      );
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(
        flat(text),
        contains(
          'Fault found: NOT RECORDED (this is not a record that there was '
          'none)',
        ),
      );
      expect(text, contains('Work done:   NOT RECORDED'));
    });

    test('carries the entry count and head hash, and says why', () {
      final register = registerWithHistory(visits: 2);
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(
        flat(text),
        contains('Entries in the register when this was produced: 3'),
      );
      expect(text, contains('Head hash: ${register.headHash}'));
      expect(flat(text), contains('what makes deletion visible'));
      expect(flat(text), contains('does not prove who wrote it'));
    });

    test('marks a visit written up after the day', () {
      var register = registerWithHistory(visits: 0);
      register = register.appended(
        sealedEntry(
          id: 'e-2',
          assetTag: tag,
          kind: EntryKind.service,
          recordedAt: DateTime(2026, 3, 18, 9),
          prevHash: register.headHash,
          service: fullService(on: const ServiceDate(2026, 3, 10)),
        ),
      );
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(text, contains('[WRITTEN UP 8 DAY(S) LATER]'));
    });

    test('wraps to a width a plain-text reader can hold', () {
      final register = registerWithHistory(visits: 2);
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      for (final line in text.split('\n')) {
        // The head hash is one unbreakable 64-character token plus its label.
        if (line.startsWith('Head hash:')) continue;
        expect(line.length, lessThanOrEqualTo(82), reason: line);
      }
    });

    test('prints the opaque tag, not an internal id', () {
      final register = registerWithHistory(visits: 1);
      final text = serviceReceiptText(
        register,
        AssetView.of(register, tag)!,
        today,
        producedAt: DateTime(2026, 4, 1, 10),
      );
      expect(text, contains('Asset tag:    7K2M-9XQ4-PT'));
    });
  });
}
