import 'package:flutter/material.dart';

import '../domain/asset.dart';
import '../domain/history.dart';
import '../domain/tag.dart';
import 'app_scope.dart';
import 'asset_form_screen.dart';
import 'asset_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Every asset this device knows, and the box a scanned tag goes into.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _lookup = TextEditingController();

  /// What to say about the last lookup. Set loudly on a miss: a tag this
  /// register has never seen must never be rendered as an asset with an empty
  /// history.
  String? _lookupProblem;

  @override
  void dispose() {
    _lookup.dispose();
    super.dispose();
  }

  void _openScanned() {
    final store = AssetScope.read(context);
    final raw = _lookup.text;
    if (raw.trim().isEmpty) {
      setState(() => _lookupProblem = 'Type or paste a tag first.');
      return;
    }
    final tag = readScannedTag(raw);
    if (tag == null) {
      setState(
        () => _lookupProblem =
            'That is not an asset tag from this app. A tag is '
            '$tagLength characters, and the QR code on a sticker reads '
            '"$tagScheme:" followed by it. A code from another app, a product '
            'barcode or a web link will not open anything here.',
      );
      return;
    }
    if (!store.register.knowsTag(tag)) {
      setState(
        () => _lookupProblem =
            'NO ASSET IN THIS REGISTER CARRIES THE TAG ${prettyTag(tag)}.\n\n'
            'This is not an asset with no history. It is a tag this device '
            'has never seen. Either the sticker belongs to another device\'s '
            'register, or it was mistyped, or the asset was never registered '
            'here. Nothing has been created.',
      );
      return;
    }
    setState(() => _lookupProblem = null);
    _lookup.clear();
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => AssetScreen(assetTag: tag)));
  }

  Future<void> _registerAsset() async {
    final tag = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const AssetFormScreen()),
    );
    if (tag == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => AssetScreen(assetTag: tag)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AssetScope.of(context);
    final register = store.register;
    final chain = store.verify();
    final tags = register.assetTags;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Asset tags'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings, stickers and exports',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          if (store.loadProblem != null) ...<Widget>[
            NoticeBox(store.loadProblem!, level: FindingLevel.severe),
            SectionCard.gap(),
          ],
          if (!store.isPersistent) ...<Widget>[
            const NoticeBox(
              'This device gave the app nowhere to keep the register. '
              'Everything written now will be gone when the app closes.',
              level: FindingLevel.severe,
            ),
            SectionCard.gap(),
          ],
          if (store.saveProblem != null) ...<Widget>[
            NoticeBox(store.saveProblem!, level: FindingLevel.severe),
            SectionCard.gap(),
          ],
          if (chain.needsAttention) ...<Widget>[
            NoticeBox(chain.headline, level: FindingLevel.severe),
            SectionCard.gap(),
          ],

          SectionCard(
            title: 'Scanned a sticker?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: _lookup,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Asset tag, or the whole scanned code',
                    hintText: 'AQS1:7K2M9XQ4PT',
                  ),
                  onSubmitted: (_) => _openScanned(),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _openScanned,
                  child: const Text('Open this asset'),
                ),
                const SizedBox(height: 10),
                Text(
                  'This app does not open the camera. Your phone\'s own camera '
                  'already reads QR codes: point it at the sticker and it '
                  'shows the code, which you paste or type here. A camera '
                  'decoder would mean another plugin, and on the web it '
                  'fetches its decoder from a CDN - which would break the one '
                  'promise this app makes, that it never reaches the network.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (_lookupProblem != null) ...<Widget>[
            SectionCard.gap(),
            NoticeBox(_lookupProblem!, level: FindingLevel.severe),
          ],
          SectionCard.gap(),

          if (tags.isEmpty)
            const NoticeBox(
              'No assets registered on this device yet. Register the first one '
              'and the app issues it a tag; print the sticker from settings '
              'and stick it on the unit.',
              level: FindingLevel.notice,
            )
          else
            SectionCard(
              title: '${tags.length} asset(s) on this device',
              child: Column(
                children: <Widget>[
                  for (final tag in tags) _AssetTile(assetTag: tag),
                ],
              ),
            ),

          SectionCard.gap(),
          Text(
            'Everything on this screen is on this device and nowhere else. '
            'There is no account, no server and no sync, and the app makes no '
            'network calls at all - which is the point, because the plant room '
            'has no signal. Nothing here is ever queued for anywhere else.',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          SectionCard.gap(),
          Text(
            chain.headline,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _registerAsset,
        icon: const Icon(Icons.add),
        label: const Text('Register an asset'),
      ),
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.assetTag});

  final String assetTag;

  @override
  Widget build(BuildContext context) {
    final register = AssetScope.of(context).register;
    final view = AssetView.of(register, assetTag);
    final scheme = Theme.of(context).colorScheme;
    if (view == null) {
      // Cannot normally happen: assetTags comes from the register. Shown
      // rather than skipped, because a tag that lists but will not open is
      // exactly the kind of thing that must not disappear quietly.
      return ListTile(
        title: Text(prettyTag(assetTag)),
        subtitle: const Text('COULD NOT BE READ BACK FROM THE REGISTER'),
      );
    }
    final identity = view.identity;
    final open = view.openIssues.length;
    final empty = view.hasNoRecordedHistory;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        identity?.summaryLine ?? 'Details could not be read',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SizedBox(height: 2),
          Text(
            <String>[
              if (identity != null && identity.customerName.trim().isNotEmpty)
                identity.customerName.trim(),
              if (identity != null && identity.siteLocation.trim().isNotEmpty)
                identity.siteLocation.trim(),
            ].join(', '),
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            empty
                ? 'NO SERVICE HISTORY RECORDED'
                : '${view.standingVisits.length} visit(s), last '
                      '${view.lastVisit!.service!.serviceDate.label}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: empty ? FontWeight.w700 : FontWeight.w400,
              color: empty
                  ? AppTheme.findingInk(FindingLevel.severe, scheme)
                  : scheme.onSurfaceVariant,
            ),
          ),
          if (open > 0)
            Text(
              '$open OPEN ISSUE(S)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.findingInk(FindingLevel.severe, scheme),
              ),
            ),
        ],
      ),
      trailing: Text(
        prettyTag(assetTag),
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AssetScreen(assetTag: assetTag),
        ),
      ),
    );
  }
}
