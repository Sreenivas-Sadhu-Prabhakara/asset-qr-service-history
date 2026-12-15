import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/export.dart';
import 'package:assetqr/domain/tag.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The sticker is on an air conditioner in a lobby. Anyone in the building can
/// photograph it, so these tests are the ones that matter most: the code on
/// the sticker must carry the key and nothing else.
void main() {
  const tag = '7K2M9XQ4PT';

  /// Every word of four letters or more from a fully-populated asset and
  /// visit: the things a stranger must not be able to read off a sticker.
  final secrets = <String>{
    for (final field in <String>[
      fullIdentity.assetType,
      fullIdentity.make,
      fullIdentity.model,
      fullIdentity.serialNumber,
      fullIdentity.customerName,
      fullIdentity.siteLocation,
      fullIdentity.notes,
      fullIdentity.installDate!.iso,
      fullIdentity.warranty!.source,
      fullIdentity.warranty!.covers,
      fullIdentity.warranty!.startBasis,
      fullService().faultFound,
      fullService().workDone,
      fullService().technician,
      fullService().openIssue,
      fullService().partsUsed.join(' '),
    ])
      for (final word in field.split(RegExp(r'[^A-Za-z0-9]+')))
        if (word.length >= 4) word.toLowerCase(),
  };

  test('the fixture really does have something to leak', () {
    // Guards the guard: a secrets set that quietly came out empty would make
    // every assertion below pass for the wrong reason.
    expect(secrets.length, greaterThan(15));
    expect(secrets, contains('voltas'));
    expect(secrets, contains('vlt9931547'));
    expect(secrets, contains('meridian'));
    expect(secrets, contains('bandra'));
    expect(secrets, contains('compressor'));
  });

  group('the QR payload', () {
    test('is the scheme and the tag, and nothing else at all', () {
      expect(qrPayloadFor(tag), 'AQS1:7K2M9XQ4PT');
      expect(qrPayloadFor(tag).length, tagScheme.length + 1 + tagLength);
    });

    test('carries no asset, customer, site or fault detail', () {
      final payload = qrPayloadFor(tag).toLowerCase();
      for (final secret in secrets) {
        expect(payload, isNot(contains(secret)), reason: secret);
      }
    });

    test('is not a URL, so a scan cannot reach any server', () {
      final payload = qrPayloadFor(tag);
      expect(payload, isNot(contains('://')));
      expect(payload.toLowerCase(), isNot(contains('http')));
      expect(payload.toLowerCase(), isNot(contains('www.')));
      expect(payload, isNot(contains('.com')));
    });

    test('says nothing about when the asset was registered', () {
      // A clock-derived tag would tell a stranger with two stickers which unit
      // went in first. The tag is random, so it tells them nothing.
      final a = newAssetTag();
      final b = newAssetTag();
      expect(a, isNot(b));
      expect(int.tryParse(a), isNull);
      expect(a.length, tagLength);
    });
  });

  group('the sticker sheet', () {
    test('prints the tag and the firm, and no asset detail', () {
      final html = stickerSheetHtml(
        <String>[tag],
        // Deliberately shares no word with the asset fixture, so a hit below
        // is a real leak and not the firm's own name coming back.
        firmName: 'Dakshin Mechanical Works',
      ).toLowerCase();
      expect(html, contains('7k2m-9xq4-pt'));
      expect(html, contains('dakshin mechanical works'));
      for (final secret in secrets) {
        expect(html, isNot(contains(secret)), reason: secret);
      }
    });

    test('fetches nothing when it is printed', () {
      final html = stickerSheetHtml(<String>[tag], firmName: 'Acme');
      expect(html, isNot(contains('<script')));
      expect(html, isNot(contains('<link')));
      expect(html, isNot(contains('@import')));
      expect(html, isNot(contains('src=')));
      // The SVG namespace is a name, not a thing that gets fetched.
      expect(
        html.replaceAll('xmlns="http://www.w3.org/2000/svg"', ''),
        isNot(contains('http')),
      );
    });

    test('holds one sticker per tag, each with its own code', () {
      final html = stickerSheetHtml(<String>[tag, 'ZZ11YY22XX']);
      expect('class="sticker"'.allMatches(html).length, 2);
      expect(html, contains('7K2M-9XQ4-PT'));
      expect(html, contains('ZZ11-YY22-XX'));
      expect('<svg'.allMatches(html).length, 2);
    });

    test('says on the sheet itself why the code is empty', () {
      final html = stickerSheetHtml(<String>[tag]);
      expect(html, contains('carries the tag and nothing else'));
      expect(html, contains('photograph a sticker'));
    });
  });

  group('exported filenames', () {
    test('carry no tag, customer, site or date', () {
      // A filename travels through a file picker, a chat preview and a backup
      // index, all of which show it to people who never saw the contents.
      for (final name in <String>[
        registerCsvFileName,
        backupJsonFileName,
        receiptFileName,
        stickerSheetFileName,
      ]) {
        expect(name.toLowerCase(), isNot(contains(tag.toLowerCase())));
        expect(name, isNot(contains(RegExp(r'\d{4}-\d{2}-\d{2}'))));
        for (final secret in secrets) {
          expect(name.toLowerCase(), isNot(contains(secret)), reason: name);
        }
      }
    });

    test('are fixed, so none can be built from a record', () {
      expect(registerCsvFileName, 'assetqr-register.csv');
      expect(backupJsonFileName, 'assetqr-backup.json');
      expect(receiptFileName, 'assetqr-receipt.txt');
      expect(stickerSheetFileName, 'assetqr-stickers.html');
    });
  });

  test('entry ids carry nothing about the asset either', () {
    final entry = sealedEntry(
      id: 'e-abc-1',
      assetTag: tag,
      kind: EntryKind.assetRegistered,
      recordedAt: DateTime(2026, 1, 5),
      prevHash: 'x',
      identity: fullIdentity,
    );
    for (final secret in secrets) {
      expect(entry.id.toLowerCase(), isNot(contains(secret)), reason: secret);
    }
  });
}
