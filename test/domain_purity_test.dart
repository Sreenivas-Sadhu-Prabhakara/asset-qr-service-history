import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the promises the code makes that a reader cannot check by reading
/// one file: the rules run without a device, nothing reaches the network,
/// nothing is fetched to draw the interface, and there is no path anywhere
/// that edits or deletes a written entry.
void main() {
  final domain = Directory('lib/domain');

  Iterable<File> dartFiles(Directory dir) => dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  test('the domain directory holds the rules', () {
    expect(domain.existsSync(), isTrue);
    expect(dartFiles(domain).length, greaterThanOrEqualTo(6));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:shared_preferences/',
      'package:share_plus/',
    ];

    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }
    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    // The technician is in a plant room with no signal. There is no backend,
    // no lookup service and no QR service: the encoder is in this repository.
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'googleapis',
      'gstatic',
      'firebase',
    ];

    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${file.path}: $needle');
      }
    }
    expect(offences, isEmpty, reason: 'the tool fetches nothing at all');
  });

  test('nothing in the app claims anything is synced', () {
    // There is one register on one device. A word like "synced" or "uploaded"
    // anywhere in the interface would be a promise the app cannot keep.
    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      for (final line in file.readAsStringSync().split('\n')) {
        final lower = line.toLowerCase();
        if (lower.trimLeft().startsWith('//')) continue;
        for (final needle in <String>['synced', 'syncing', 'uploaded']) {
          if (lower.contains(needle)) {
            offences.add('${file.path}: ${line.trim()}');
          }
        }
      }
    }
    expect(offences, isEmpty);
  });

  test('there is no edit or delete path for a written entry', () {
    // Append-only is a property of the code, not a promise in a README. The
    // register exposes exactly one way to change the entry list, and nothing
    // in the data layer reaches into it.
    final registerSource = File('lib/domain/register.dart').readAsStringSync();
    for (final needle in <String>[
      'entries.removeAt',
      'entries.removeWhere',
      'entries.remove(',
      'entries.clear',
      'entries.insert',
      'entries.sort',
    ]) {
      expect(
        registerSource,
        isNot(contains(needle)),
        reason: 'register.dart must not $needle',
      );
    }
    // Reading entries[i] is how the chain is walked; writing to one is not
    // allowed anywhere.
    expect(
      RegExp(r'entries\[[^\]]*\]\s*=').hasMatch(registerSource),
      isFalse,
      reason: 'no entry is ever assigned over',
    );
    // Appending is the only mutation, and it builds a new list.
    expect(registerSource, contains('Register appended(AssetEntry entry)'));

    for (final file in dartFiles(Directory('lib/data'))) {
      final source = file.readAsStringSync();
      for (final needle in <String>['.entries.remove', '.entries.clear']) {
        expect(source, isNot(contains(needle)), reason: '${file.path} $needle');
      }
      expect(
        RegExp(r'entries\[[^\]]*\]\s*=').hasMatch(source),
        isFalse,
        reason: file.path,
      );
    }
  });

  test('a recording time can only come from the write path', () {
    // No draft has a field for it, so no screen, import or test can supply
    // one. The clock is read inside AssetStore and nowhere else in lib/.
    final assetSource = File('lib/domain/asset.dart').readAsStringSync();
    final draftsOnly = assetSource
        .split(
          '// ---------------------------------------------------------------- drafts',
        )
        .last;
    expect(draftsOnly, isNot(contains('recordedAt')));
    expect(draftsOnly, isNot(contains('DateTime')));

    final clockUsers = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      if (file.readAsStringSync().contains('DateTime.now()')) {
        clockUsers.add(file.path.replaceAll(r'\', '/'));
      }
    }
    // The screens read the clock to show today's date and to default a form;
    // only the store reads it for an entry, which store_test checks.
    expect(clockUsers, contains('lib/data/asset_store.dart'));
    expect(clockUsers, isNot(contains('lib/domain/register.dart')));
  });

  test('no quantity in the domain is held in a double', () {
    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        if (!RegExp(r'\bdouble\b').hasMatch(line)) continue;
        if (line.trimLeft().startsWith('///')) continue;
        if (line.trimLeft().startsWith('//')) continue;
        offences.add('${file.path}: ${line.trim()}');
      }
    }
    expect(offences, isEmpty);
  });

  test('every character the UI shows is one the bundled font draws', () {
    // Flutter's web engine silently downloads a fallback font from
    // fonts.gstatic.com for a glyph it decides the registered font cannot
    // draw. A sibling tool in this catalog measured that in a real browser:
    // the em dash, the middle dot and the curly apostrophe each triggered a
    // download even though the bundled Roboto declares them. Bundling the font
    // is therefore not enough, so the interface is written in ASCII and the
    // allow-list below is empty. Adding a character to it means proving in a
    // browser that it fetches nothing.
    const allowed = <int>{};
    expect(
      allowed,
      isEmpty,
      reason: 'if this list grows, the browser check must be re-run',
    );

    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final rune in source.runes) {
        if (rune < 0x80 || allowed.contains(rune)) continue;
        offences.add(
          '${file.path}: U+'
          '${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
        );
      }
      for (final m in RegExp(
        r'\\u\{?([0-9a-fA-F]{4,6})\}?',
      ).allMatches(source)) {
        final rune = int.parse(m.group(1)!, radix: 16);
        if (rune < 0x80 || allowed.contains(rune)) continue;
        offences.add('${file.path}: escaped U+${m.group(1)!.toUpperCase()}');
      }
    }
    expect(offences.toSet(), isEmpty);
  });

  test('the font is bundled under the family name the engine looks for', () {
    // Registering the same file under another family name does not stop the
    // fetch: the web engine resolves its default text style by the name
    // "Roboto", so that is the name it has to be registered under.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: Roboto'));
    for (final weight in <String>['Regular', 'Medium', 'Bold']) {
      expect(pubspec, contains('fonts/Roboto-$weight.ttf'));
      expect(File('fonts/Roboto-$weight.ttf').existsSync(), isTrue);
    }
    expect(
      File('fonts/Roboto_LICENSE.txt').existsSync(),
      isTrue,
      reason: 'a bundled font ships with its licence',
    );
    expect(
      File('lib/ui/theme.dart').readAsStringSync(),
      contains("fontFamily: 'Roboto'"),
    );
  });

  test('the dependencies are the three the README justifies', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final runtime = pubspec
        .split('dev_dependencies:')
        .first
        .split('dependencies:')
        .last;
    const expected = <String>['crypto', 'shared_preferences', 'share_plus'];
    final found = RegExp(r'^  ([a-z_]+):', multiLine: true)
        .allMatches(runtime)
        .map((m) => m.group(1)!)
        .where((name) => name != 'flutter')
        .toList();
    expect(found..sort(), (List<String>.of(expected)..sort()));
  });

  test('there is no barcode package, by design', () {
    // The QR encoder is in lib/domain/qr.dart and is checked against the
    // standard's published reference data.
    final pubspec = File('pubspec.yaml').readAsStringSync().toLowerCase();
    for (final needle in <String>[
      'qr_flutter',
      'qr:',
      'barcode',
      'mobile_scanner',
      'pdf:',
      'printing:',
    ]) {
      expect(pubspec, isNot(contains(needle)));
    }
    expect(File('lib/domain/qr.dart').existsSync(), isTrue);
  });

  test('no platform folder is committed that this build does not use', () {
    // The app is built and verified for the web. Android and iOS projects are
    // generated on demand; carrying unbuilt ones would be dead weight nobody
    // tests.
    for (final unused in <String>[
      'android',
      'ios',
      'macos',
      'linux',
      'windows',
    ]) {
      expect(Directory(unused).existsSync(), isFalse, reason: unused);
    }
    expect(Directory('web').existsSync(), isTrue);
  });

  test('the web build is pointed at this app\'s own rendering engine', () {
    // Flutter's default canvasKitBaseUrl is Google's CDN, which would make an
    // app that promises no network calls fetch megabytes from a third party.
    final bootstrap = File('web/flutter_bootstrap.js').readAsStringSync();
    expect(bootstrap, contains("canvasKitBaseUrl: 'canvaskit/'"));
  });
}
