import 'package:assetqr/data/asset_repository.dart';
import 'package:assetqr/data/asset_store.dart';
import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives the real widget tree over a register held in memory.
///
/// These cover the things a unit test cannot: that a scan of an unknown tag
/// reaches the screen as a miss, that an empty history reaches the screen as a
/// warning rather than a blank, and that the QR code on screen carries only the
/// tag.
Future<AssetStore> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final store = AssetStore(AssetRepository.unavailable());
  await tester.pumpWidget(AssetQrApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

Future<void> clearSnackBar(WidgetTester tester) async {
  final messenger = find.byType(ScaffoldMessenger);
  if (messenger.evaluate().isEmpty) return;
  tester.state<ScaffoldMessengerState>(messenger).removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

/// Registers one asset through the real form and returns its tag.
Future<String> registerAsset(
  WidgetTester tester,
  AssetStore store, {
  bool withWarranty = false,
}) async {
  await tester.tap(find.text('Register an asset'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Type of asset'),
    'Split AC 1.5 TR',
  );
  await tester.enterText(find.widgetWithText(TextFormField, 'Make'), 'Voltas');
  if (withWarranty) {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Length in months'),
      '60',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Runs from'),
      '2024-04-18',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Where these figures come from'),
      'Invoice VLT-4471',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'What it covers'),
      'compressor only',
    );
  }
  await tester.pumpAndSettle();
  await tester.tap(find.text('Register and issue a tag'));
  await tester.pumpAndSettle();
  await clearSnackBar(tester);
  return store.register.assetTags.single;
}

void main() {
  testWidgets('an empty register says what it is and is not', (tester) async {
    await pumpApp(tester);
    expect(find.text('Asset tags'), findsOneWidget);
    expect(
      find.textContaining('No assets registered on this device yet'),
      findsOneWidget,
    );
    expect(find.text('Register an asset'), findsOneWidget);
    // The offline promise is on the first screen, not buried in a README.
    expect(
      find.textContaining('no account, no server and no sync'),
      findsOneWidget,
    );
  });

  testWidgets('a device with no storage says nothing is being kept', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(
      find.textContaining('gave the app nowhere to keep the register'),
      findsOneWidget,
    );
  });

  testWidgets('a scan of an unknown tag is a loud miss, not an empty asset', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Asset tag, or the whole scanned code'),
      'ZZZZZZZZZZ',
    );
    await tester.tap(find.text('Open this asset'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('NO ASSET IN THIS REGISTER CARRIES THE TAG'),
      findsOneWidget,
    );
    expect(
      find.textContaining('This is not an asset with no history'),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing has been created'), findsOneWidget);
    // It did not navigate anywhere.
    expect(find.text('Asset tags'), findsOneWidget);
  });

  testWidgets('a scan of something that is not a tag says so', (tester) async {
    await pumpApp(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Asset tag, or the whole scanned code'),
      'https://example.com/unit/42',
    );
    await tester.tap(find.text('Open this asset'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('not an asset tag from this app'),
      findsOneWidget,
    );
  });

  testWidgets('a registered asset with no visits reads as a prompt, not a '
      'clean bill', (tester) async {
    final store = await pumpApp(tester);
    final tag = await registerAsset(tester, store);

    // The asset screen opens straight after registering.
    expect(find.textContaining('NO SERVICE HISTORY RECORDED'), findsWidgets);
    // Said in the history card and again in the findings: the one sentence
    // this tool exists for is not something a reader can scroll past.
    expect(
      find.textContaining('NOT a record that this asset has had no faults'),
      findsWidgets,
    );
    // No warranty entered: said as "not recorded", never as lapsed.
    expect(find.text('NO WARRANTY RECORDED for this asset'), findsOneWidget);
    expect(
      find.textContaining('NOT a record that the warranty has lapsed'),
      findsWidgets,
    );
    // The missing serial is flagged rather than shown as a blank.
    expect(find.text('NOT RECORDED'), findsWidgets);

    // The QR code on screen carries the tag and nothing else.
    expect(find.text('AQS1:$tag'), findsOneWidget);
    expect(
      find.textContaining('That string above is everything'),
      findsOneWidget,
    );
  });

  testWidgets('a warranty verdict shows the figures it came from', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await registerAsset(tester, store, withWarranty: true);
    expect(
      find.textContaining('Within the recorded warranty term'),
      findsOneWidget,
    );
    expect(find.text('Term entered: 5 years (60 months)'), findsOneWidget);
    expect(find.text('Taken from: Invoice VLT-4471'), findsOneWidget);
    expect(find.text('Last day of cover: 18 Apr 2029'), findsOneWidget);
    expect(
      find.textContaining('not from any manufacturer data in this app'),
      findsOneWidget,
    );
  });

  testWidgets('a visit with nothing recorded says NOT RECORDED, in words', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final tag = await registerAsset(tester, store);

    await tester.tap(find.text('Log a visit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Who did the work'),
      'S. Pillai',
    );
    await tester.pumpAndSettle();
    // Both three-state controls left at "Not recorded", which is allowed and
    // which the form warns about before it is written.
    expect(
      find.textContaining('It will never read as "no fault found"'),
      findsOneWidget,
    );

    await tester.tap(find.text('Write it into the register'));
    await tester.pumpAndSettle();
    await clearSnackBar(tester);

    final entry = store.register.entriesFor(tag).last;
    expect(entry.kind, EntryKind.service);
    expect(entry.service!.faultStatus, Recorded.notRecorded);
    expect(
      find.textContaining(
        'NOT RECORDED. This is not a record that there was no fault',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('did not record whether a fault was found'),
      findsOneWidget,
    );
  });

  testWidgets('a fault and an open issue reach the screen as warnings', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final tag = await registerAsset(tester, store);

    await tester.tap(find.text('Log a visit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Who did the work'),
      'S. Pillai',
    );
    await tester.tap(find.text('A fault, written below'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'The fault'),
      'Compressor not starting, humming on contactor pull-in',
    );
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Left unfinished, in the next technician\'s words',
      ),
      'Start capacitor to be replaced, not carried on the van',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write it into the register'));
    await tester.pumpAndSettle();
    await clearSnackBar(tester);

    expect(store.register.entriesFor(tag).length, 2);
    expect(find.text('1 open issue(s) on this asset'), findsOneWidget);
    expect(find.textContaining('Start capacitor to be replaced'), findsWidgets);
    expect(find.textContaining('recorded a fault and no work'), findsOneWidget);
  });

  testWidgets('a visit cannot be logged for tomorrow, and the refusal is '
      'shown', (tester) async {
    final store = await pumpApp(tester);
    await registerAsset(tester, store);

    await tester.tap(find.text('Log a visit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Who did the work'),
      'S. Pillai',
    );
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Date of the visit'),
      '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-'
      '${tomorrow.day.toString().padLeft(2, '0')}',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write it into the register'));
    await tester.pumpAndSettle();

    expect(find.textContaining('later than today'), findsOneWidget);
    expect(store.register.entries.length, 1);
  });

  testWidgets('settings explains who can read the data and what the chain '
      'cannot catch', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(
      find.textContaining('Anyone who can unlock this device'),
      findsOneWidget,
    );
    expect(find.textContaining('entries deleted from the end'), findsOneWidget);
    expect(
      find.textContaining('Individual entries cannot be deleted at all'),
      findsOneWidget,
    );
    // The cross-links to the siblings that own the other half of the job.
    expect(find.textContaining('amc-renewal-revenue-engine'), findsOneWidget);
  });
}
