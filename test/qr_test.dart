import 'package:assetqr/domain/qr.dart';
import 'package:flutter_test/flutter_test.dart';

/// The encoder is checked against published reference data, because an encoder
/// that is wrong prints a hundred stickers nobody can scan before anyone
/// notices.
///
/// Every expectation below is a figure from ISO/IEC 18004 or the worked
/// example its literature uses, not a value read back out of this code.
void main() {
  group('Reed-Solomon', () {
    test('matches the known vector for "HELLO WORLD" at version 1, level M', () {
      // The 16 data codewords "HELLO WORLD" encodes to at 1-M, and the 10
      // error-correction codewords the standard's worked example gives for it.
      const data = <int>[
        32,
        91,
        11,
        120,
        209,
        114,
        220,
        77,
        67,
        64,
        236,
        17,
        236,
        17,
        236,
        17,
      ];
      const want = <int>[196, 35, 39, 119, 235, 215, 231, 226, 93, 23];
      expect(rsRemainder(data, rsDivisor(10)), want);
    });

    test('the field multiply has the properties GF(2^8) requires', () {
      expect(gfMul(0, 157), 0);
      expect(gfMul(157, 1), 157);
      // Commutative, and every product stays inside one byte.
      for (var a = 0; a < 256; a += 17) {
        for (var b = 0; b < 256; b += 13) {
          final product = gfMul(a, b);
          expect(product, gfMul(b, a));
          expect(product, inInclusiveRange(0, 255));
        }
      }
    });
  });

  test('the format words match the Annex C table for level M', () {
    const want = <int, String>{
      0: '101010000010010',
      1: '101000100100101',
      4: '100010111111001',
      7: '100101010100000',
    };
    want.forEach((mask, bits) {
      expect(
        formatBits(mask).toRadixString(2).padLeft(15, '0'),
        bits,
        reason: 'mask $mask',
      );
    });
  });

  test('the version word matches Annex D', () {
    expect(versionBits(7), 0x07C94);
    expect(
      versionBits(7).toRadixString(2).padLeft(18, '0'),
      '000111110010010100',
    );
  });

  test('the alignment patterns sit where the standard puts them', () {
    const want = <int, List<int>>{
      1: <int>[],
      2: <int>[6, 18],
      7: <int>[6, 22, 38],
      15: <int>[6, 26, 48, 70],
      32: <int>[6, 34, 60, 86, 112, 138],
      40: <int>[6, 30, 58, 86, 114, 142, 170],
    };
    want.forEach((version, positions) {
      expect(alignmentPositions(version), positions, reason: 'v$version');
    });
  });

  test('the data capacity matches the level-M capacity table', () {
    // Total data codewords at level M. From the standard's capacity table.
    const want = <int, int>{1: 16, 2: 28, 5: 86, 10: 216, 20: 669, 40: 2334};
    want.forEach((version, codewords) {
      expect(dataCodewordsAtLevelM(version), codewords, reason: 'v$version');
    });
  });

  group('Encode', () {
    test('chooses the smallest version that holds the text', () {
      const cases = <int, int>{
        1: 1,
        14: 1,
        15: 2,
        26: 2,
        213: 10,
        214: 11,
        2331: 40,
      };
      cases.forEach((bytes, version) {
        final code = QrCode.encode('a' * bytes);
        expect(code.version, version, reason: '$bytes bytes');
        expect(code.size, version * 4 + 17);
      });
    });

    test('refuses text that will not fit, loudly', () {
      // A blank square where a QR code should be is the failure that gets
      // printed onto a sheet of stickers before anyone notices.
      expect(() => QrCode.encode('a' * 2332), throwsA(isA<QrTooLong>()));
    });

    test('draws the finder, timing and dark modules the standard requires', () {
      final code = QrCode.encode('AQS1:7K2M9XQ4PT');
      // Top-left finder: dark 7x7 outer ring.
      for (var i = 0; i < 7; i++) {
        expect(code.isDark(i, 0), isTrue, reason: 'top edge at $i');
        expect(code.isDark(0, i), isTrue, reason: 'left edge at $i');
        expect(code.isDark(6, i), isTrue, reason: 'inner right edge at $i');
        expect(code.isDark(i, 6), isTrue, reason: 'inner bottom edge at $i');
      }
      // The whole 7x7: dark everywhere except the one light ring, which is
      // the module two steps from the centre.
      for (var dy = 0; dy < 7; dy++) {
        for (var dx = 0; dx < 7; dx++) {
          final ring = ((dx - 3).abs() > (dy - 3).abs())
              ? (dx - 3).abs()
              : (dy - 3).abs();
          expect(code.isDark(dx, dy), ring != 2, reason: 'finder $dx,$dy');
        }
      }
      // The timing patterns alternate.
      for (var i = 8; i < code.size - 8; i++) {
        expect(code.isDark(i, 6), i.isEven, reason: 'row timing at $i');
        expect(code.isDark(6, i), i.isEven, reason: 'column timing at $i');
      }
      // The module that is always dark.
      expect(code.isDark(8, code.size - 8), isTrue);
    });

    test('is deterministic, so the sticker and the screen agree', () {
      final a = QrCode.encode('AQS1:7K2M9XQ4PT');
      final b = QrCode.encode('AQS1:7K2M9XQ4PT');
      expect(a.mask, b.mask);
      expect(a.matrix.toString(), b.matrix.toString());
    });

    test('two different tags produce different symbols', () {
      final a = QrCode.encode('AQS1:7K2M9XQ4PT').matrix.toString();
      final b = QrCode.encode('AQS1:7K2M9XQ4PV').matrix.toString();
      expect(a, isNot(b));
    });

    test('the SVG carries the four-module quiet zone and nothing external', () {
      final svg = QrCode.encode('AQS1:7K2M9XQ4PT').svg();
      final size = QrCode.encode('AQS1:7K2M9XQ4PT').size;
      expect(svg, contains('viewBox="0 0 ${size + 8} ${size + 8}"'));
      expect(svg, contains('fill="#000"'));
      expect(svg, contains('xmlns="http://www.w3.org/2000/svg"'));
      // The XML namespace is the only URL in it: no image, font or script is
      // referenced, so a printed sheet fetches nothing.
      expect(
        svg.replaceAll('xmlns="http://www.w3.org/2000/svg"', ''),
        isNot(contains('http')),
      );
      expect(svg, isNot(contains('href')));
    });
  });
}
