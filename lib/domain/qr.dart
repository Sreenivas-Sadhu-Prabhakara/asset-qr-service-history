/// Encodes text as a QR Code (ISO/IEC 18004) and draws it as SVG.
///
/// A technician standing in a plant room with no signal has to get from the
/// sticker on the chiller to that chiller's history. The app therefore carries
/// its own encoder: it makes no outbound request of any kind, so it cannot ask
/// an online generator for an image, and no barcode package is in the
/// dependency list.
///
/// Byte mode, error-correction level M, versions 1 to 40, with the mask chosen
/// by the standard's penalty rules.
///
/// This is a Dart port of the encoder two sibling Open MSME tools already ship
/// in Go, and its tables are checked against the same published reference data
/// in `test/qr_test.dart`: the Reed-Solomon vector for "HELLO WORLD" at 1-M,
/// the Annex C format words, the Annex D version word, the alignment-pattern
/// positions and the level-M capacity table.
///
/// **No physical scanner has been in the loop.** The tables match the
/// published reference data; whether a given phone reads a given printed
/// sticker at a given size depends on the printer and the lens, and this
/// project has not tested that. See the README.
///
/// shortcut: level M only (15% recovery); add the L/Q/H tables if a tag ever
/// has to survive being painted over.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// Thrown when the text will not fit a version-40 symbol at level M.
///
/// Thrown rather than returned as an empty image: a blank square where a QR
/// code should be is the kind of silent failure that gets printed onto a
/// hundred stickers before anybody notices.
class QrTooLong implements Exception {
  const QrTooLong(this.byteLength);

  final int byteLength;

  @override
  String toString() =>
      'QrTooLong: $byteLength bytes will not fit a QR code at level M';
}

/// Total error-correction codewords per block at level M, by version.
const List<int> _eccPerBlock = <int>[
  -1, //
  10, 16, 26, 18, 24, 16, 18, 22, 22, 26,
  30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
  26, 28, 28, 28, 28, 28, 28, 28, 28, 28,
  28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
];

/// Error-correction blocks per symbol at level M, by version.
const List<int> _numBlocks = <int>[
  -1, //
  1, 1, 1, 2, 2, 4, 4, 4, 5, 5,
  5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
  17, 17, 18, 20, 21, 23, 25, 26, 28, 29,
  31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
];

/// A finished symbol: [size] x [size] modules, true meaning dark.
class QrCode {
  QrCode._(this.version, this.size)
    : _modules = List<List<bool>>.generate(
        size,
        (_) => List<bool>.filled(size, false),
        growable: false,
      ),
      _isFunction = List<List<bool>>.generate(
        size,
        (_) => List<bool>.filled(size, false),
        growable: false,
      );

  /// Builds the smallest symbol that holds [text], as UTF-8 bytes.
  factory QrCode.encode(String text) {
    final data = _utf8Bytes(text);

    var version = 0;
    for (var v = 1; v <= 40; v++) {
      final ccBits = v >= 10 ? 16 : 8;
      if (4 + ccBits + data.length * 8 <= dataCodewordsAtLevelM(v) * 8) {
        version = v;
        break;
      }
    }
    if (version == 0) throw QrTooLong(data.length);

    final ccBits = version >= 10 ? 16 : 8;
    final bits = _BitBuffer()
      ..append(0x4, 4) // byte mode
      ..append(data.length, ccBits);
    for (final b in data) {
      bits.append(b, 8);
    }
    final capacity = dataCodewordsAtLevelM(version) * 8;
    final terminator = capacity - bits.length;
    bits.append(0, terminator < 4 ? terminator : 4);
    bits.append(0, (8 - bits.length % 8) % 8);
    var pad = 0xEC;
    while (bits.length < capacity) {
      bits.append(pad, 8);
      pad ^= 0xEC ^ 0x11;
    }

    final codewords = List<int>.filled(bits.length ~/ 8, 0);
    for (var i = 0; i < bits.length; i++) {
      if (bits[i]) codewords[i >> 3] |= 1 << (7 - (i & 7));
    }

    final code = QrCode._(version, version * 4 + 17)
      .._drawFunctionPatterns()
      .._drawCodewords(_addEccAndInterleave(codewords, version));

    var best = 0;
    var bestPenalty = -1;
    for (var mask = 0; mask < 8; mask++) {
      code._applyMask(mask);
      code._drawFormatBits(mask);
      final p = code._penalty();
      if (bestPenalty < 0 || p < bestPenalty) {
        best = mask;
        bestPenalty = p;
      }
      code._applyMask(mask); // XOR undoes it
    }
    code._mask = best;
    code._applyMask(best);
    code._drawFormatBits(best);
    return code;
  }

  /// 1 to 40.
  final int version;

  /// Modules per side, `version * 4 + 17`.
  final int size;

  final List<List<bool>> _modules;
  final List<List<bool>> _isFunction;

  int _mask = 0;

  /// The data mask the penalty rules chose, 0 to 7.
  int get mask => _mask;

  /// Whether the module at column [x], row [y] is dark.
  bool isDark(int x, int y) => _modules[y][x];

  /// The modules as rows of dark (true) and light (false), for a painter.
  List<List<bool>> get matrix =>
      _modules.map((row) => List<bool>.unmodifiable(row)).toList();

  /// The symbol as one SVG path, with the four-module quiet zone the standard
  /// requires. One module is one user unit; the caller scales it.
  ///
  /// Always black on white whatever the app theme, because a scanner needs the
  /// contrast and a grey-on-grey QR code is a QR code that does not read.
  String svg() {
    const quiet = 4;
    final n = size + 2 * quiet;
    final path = StringBuffer();
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (_modules[y][x]) path.write('M${x + quiet} ${y + quiet}h1v1h-1z');
      }
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $n $n" '
        'shape-rendering="crispEdges">'
        '<rect width="$n" height="$n" fill="#fff"/>'
        '<path fill="#000" d="$path"/></svg>';
  }

  // ------------------------------------------------------------- patterns

  void _set(int x, int y, bool dark) {
    _modules[y][x] = dark;
    _isFunction[y][x] = true;
  }

  void _drawFunctionPatterns() {
    for (var i = 0; i < size; i++) {
      _set(6, i, i % 2 == 0);
      _set(i, 6, i % 2 == 0);
    }
    for (final p in <List<int>>[
      <int>[3, 3],
      <int>[size - 4, 3],
      <int>[3, size - 4],
    ]) {
      for (var dy = -4; dy <= 4; dy++) {
        for (var dx = -4; dx <= 4; dx++) {
          final x = p[0] + dx;
          final y = p[1] + dy;
          if (x < 0 || x >= size || y < 0 || y >= size) continue;
          final d = _max(dx.abs(), dy.abs());
          _set(x, y, d != 2 && d != 4);
        }
      }
    }
    final pos = alignmentPositions(version);
    for (var i = 0; i < pos.length; i++) {
      for (var j = 0; j < pos.length; j++) {
        final corner =
            (i == 0 && j == 0) ||
            (i == 0 && j == pos.length - 1) ||
            (i == pos.length - 1 && j == 0);
        if (corner) continue; // these overlap the finders
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            _set(pos[i] + dx, pos[j] + dy, _max(dx.abs(), dy.abs()) != 1);
          }
        }
      }
    }
    _drawFormatBits(0); // reserve the area; redrawn once the mask is chosen
    _drawVersion();
  }

  void _drawFormatBits(int mask) {
    final bits = formatBits(mask);
    bool bit(int i) => (bits >> i) & 1 == 1;
    for (var i = 0; i <= 5; i++) {
      _set(8, i, bit(i));
    }
    _set(8, 7, bit(6));
    _set(8, 8, bit(7));
    _set(7, 8, bit(8));
    for (var i = 9; i < 15; i++) {
      _set(14 - i, 8, bit(i));
    }
    for (var i = 0; i < 8; i++) {
      _set(size - 1 - i, 8, bit(i));
    }
    for (var i = 8; i < 15; i++) {
      _set(8, size - 15 + i, bit(i));
    }
    _set(8, size - 8, true); // the always-dark module
  }

  void _drawVersion() {
    if (version < 7) return;
    final bits = versionBits(version);
    for (var i = 0; i < 18; i++) {
      final dark = (bits >> i) & 1 == 1;
      final a = size - 11 + i % 3;
      final b = i ~/ 3;
      _set(a, b, dark);
      _set(b, a, dark);
    }
  }

  void _drawCodewords(List<int> data) {
    var i = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5; // skip the vertical timing column
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final x = right - j;
          final y = (right + 1) & 2 == 0 ? size - 1 - vert : vert;
          if (!_isFunction[y][x] && i < data.length * 8) {
            _modules[y][x] = (data[i >> 3] >> (7 - (i & 7))) & 1 == 1;
            i++;
          }
        }
      }
    }
  }

  void _applyMask(int mask) {
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final invert = switch (mask) {
          0 => (x + y) % 2 == 0,
          1 => y % 2 == 0,
          2 => x % 3 == 0,
          3 => (x + y) % 3 == 0,
          4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
          5 => x * y % 2 + x * y % 3 == 0,
          6 => (x * y % 2 + x * y % 3) % 2 == 0,
          _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
        };
        if (invert && !_isFunction[y][x]) _modules[y][x] = !_modules[y][x];
      }
    }
  }

  /// Scores the symbol by the four rules of ISO/IEC 18004 section 7.8.3.
  int _penalty() {
    bool at(int x, int y, bool rows) => rows ? _modules[y][x] : _modules[x][y];

    // [from, to) all light, counting outside the symbol as light (the quiet
    // zone).
    bool lightRun(int from, int to, int y, bool rows) {
      for (var x = from; x < to; x++) {
        if (x >= 0 && x < size && at(x, y, rows)) return false;
      }
      return true;
    }

    const finder = <bool>[true, false, true, true, true, false, true];
    var score = 0;
    for (final rows in <bool>[true, false]) {
      for (var y = 0; y < size; y++) {
        var run = 1;
        for (var x = 1; x <= size; x++) {
          if (x < size && at(x, y, rows) == at(x - 1, y, rows)) {
            run++;
            continue;
          }
          if (run >= 5) score += 3 + run - 5;
          run = 1;
        }
        // a finder-like 1:1:3:1:1 with four light modules on one side
        for (var x = 0; x + 7 <= size; x++) {
          var match = true;
          for (var k = 0; k < finder.length; k++) {
            if (at(x + k, y, rows) != finder[k]) {
              match = false;
              break;
            }
          }
          if (match &&
              (lightRun(x - 4, x, y, rows) ||
                  lightRun(x + 7, x + 11, y, rows))) {
            score += 40;
          }
        }
      }
    }
    var dark = 0;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (_modules[y][x]) dark++;
        if (x + 1 < size && y + 1 < size) {
          final v = _modules[y][x];
          if (_modules[y][x + 1] == v &&
              _modules[y + 1][x] == v &&
              _modules[y + 1][x + 1] == v) {
            score += 3;
          }
        }
      }
    }
    final total = size * size;
    final k = ((dark * 20 - total * 10).abs() + total - 1) ~/ total - 1;
    return score + k * 10;
  }
}

// ------------------------------------------------------------------ tables

int _max(int a, int b) => a > b ? a : b;

/// Total modules available for data and error correction, by version.
int rawDataModules(int v) {
  var result = (16 * v + 128) * v + 64;
  if (v >= 2) {
    final align = v ~/ 7 + 2;
    result -= (25 * align - 10) * align - 55;
    if (v >= 7) result -= 36;
  }
  return result;
}

/// Data codewords at level M, by version: what is left for the message once
/// the error-correction codewords are taken out. Checked against the
/// standard's capacity table in the tests.
int dataCodewordsAtLevelM(int v) =>
    rawDataModules(v) ~/ 8 - _eccPerBlock[v] * _numBlocks[v];

/// Centre coordinates of the alignment patterns, by version.
List<int> alignmentPositions(int v) {
  if (v == 1) return const <int>[];
  final n = v ~/ 7 + 2;
  final step = (v * 8 + n * 3 + 5) ~/ (n * 4 - 4) * 2;
  final out = List<int>.filled(n, 0);
  out[0] = 6;
  var pos = v * 4 + 17 - 7;
  for (var i = n - 1; i >= 1; i--) {
    out[i] = pos;
    pos -= step;
  }
  return out;
}

/// The 15-bit format word for level M (indicator 00) and [mask].
int formatBits(int mask) {
  final data = 0 << 3 | mask;
  var rem = data;
  for (var i = 0; i < 10; i++) {
    rem = (rem << 1) ^ ((rem >> 9) * 0x537);
  }
  return (data << 10 | rem) ^ 0x5412;
}

/// The 18-bit version word, used from version 7 up.
int versionBits(int v) {
  var rem = v;
  for (var i = 0; i < 12; i++) {
    rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
  }
  return v << 12 | rem;
}

// ---------------------------------------------------------- Reed-Solomon

/// Multiplies two field elements in GF(2^8) modulo the QR code's primitive
/// polynomial 0x11D.
int gfMul(int x, int y) {
  var z = 0;
  for (var i = 7; i >= 0; i--) {
    z = (z << 1) ^ ((z >> 7) * 0x11D);
    z ^= ((y >> i) & 1) * x;
  }
  return z & 0xFF;
}

/// The generator polynomial's coefficients for [degree] error-correction
/// codewords, highest power first.
List<int> rsDivisor(int degree) {
  final result = List<int>.filled(degree, 0);
  result[degree - 1] = 1;
  var root = 1;
  for (var i = 0; i < degree; i++) {
    for (var j = 0; j < degree; j++) {
      result[j] = gfMul(result[j], root);
      if (j + 1 < degree) result[j] ^= result[j + 1];
    }
    root = gfMul(root, 0x02);
  }
  return result;
}

/// The error-correction codewords for [data] under [divisor].
List<int> rsRemainder(List<int> data, List<int> divisor) {
  final result = List<int>.filled(divisor.length, 0);
  for (final b in data) {
    final factor = b ^ result[0];
    for (var i = 0; i < result.length - 1; i++) {
      result[i] = result[i + 1];
    }
    result[result.length - 1] = 0;
    for (var i = 0; i < divisor.length; i++) {
      result[i] ^= gfMul(divisor[i], factor);
    }
  }
  return result;
}

List<int> _addEccAndInterleave(List<int> data, int v) {
  final blocks = _numBlocks[v];
  final eccLen = _eccPerBlock[v];
  final raw = rawDataModules(v) ~/ 8;
  final shortBlocks = blocks - raw % blocks;
  final shortLen = raw ~/ blocks;
  final divisor = rsDivisor(eccLen);

  final all = <List<int>>[];
  var k = 0;
  for (var i = 0; i < blocks; i++) {
    final n = shortLen - eccLen + (i >= shortBlocks ? 1 : 0);
    final dat = data.sublist(k, k + n);
    k += n;
    final ecc = rsRemainder(dat, divisor);
    // A placeholder so every block has the same length; it is skipped on the
    // way out.
    if (i < shortBlocks) dat.add(0);
    all.add(<int>[...dat, ...ecc]);
  }

  final out = <int>[];
  for (var i = 0; i < all[0].length; i++) {
    for (var j = 0; j < all.length; j++) {
      if (i != shortLen - eccLen || j >= shortBlocks) out.add(all[j][i]);
    }
  }
  return out;
}

// ------------------------------------------------------------------- bits

class _BitBuffer {
  final List<bool> _bits = <bool>[];

  int get length => _bits.length;
  bool operator [](int i) => _bits[i];

  void append(int value, int n) {
    for (var i = n - 1; i >= 0; i--) {
      _bits.add((value >> i) & 1 == 1);
    }
  }
}

/// UTF-8 bytes of [text], without importing `dart:convert` for three lines.
///
/// Asset tags are ASCII by construction, but the encoder is general and a
/// mis-encoded byte would print as an unreadable sticker.
List<int> _utf8Bytes(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    if (rune < 0x80) {
      out.add(rune);
    } else if (rune < 0x800) {
      out.add(0xC0 | (rune >> 6));
      out.add(0x80 | (rune & 0x3F));
    } else if (rune < 0x10000) {
      out.add(0xE0 | (rune >> 12));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    } else {
      out.add(0xF0 | (rune >> 18));
      out.add(0x80 | ((rune >> 12) & 0x3F));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    }
  }
  return out;
}
