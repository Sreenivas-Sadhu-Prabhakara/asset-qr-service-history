import 'package:flutter/material.dart';

import '../data/handover.dart';
import '../domain/export.dart';
import '../domain/history.dart';
import '../domain/asset.dart';
import '../domain/tag.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// The firm's name, the sticker sheet, the exports, the chain check, and the
/// one destructive button in the app.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  TextEditingController? _firmName;

  @override
  void dispose() {
    _firmName?.dispose();
    super.dispose();
  }

  Future<void> _hand({
    required String text,
    required String fileName,
    required String mimeType,
    required String subject,
    required String advice,
  }) async {
    final result = await handOver(
      text: text,
      fileName: fileName,
      mimeType: mimeType,
      subject: subject,
      clipboardAdvice: advice,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
  }

  Future<void> _deleteEverything() async {
    final store = AssetScope.read(context);
    final count = store.register.entries.length;
    final first = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete the whole register?'),
        content: Text(
          'This erases all $count entries and every asset on this device. '
          'There is no copy anywhere else: no server, no sync, no automatic '
          'backup. Take a backup first if you want one.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (first != true || !mounted) return;
    final second = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Last check'),
        content: const Text(
          'Every service history on this device goes, including the records a '
          'warranty claim or a dispute would rest on. This cannot be undone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (second != true || !mounted) return;
    await store.deleteEverything();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The register on this device is empty.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AssetScope.of(context);
    final register = store.register;
    final chain = store.verify();
    final tags = register.assetTags;
    _firmName ??= TextEditingController(text: register.firmName);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          SectionCard(
            title: 'Your firm',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: _firmName,
                  decoration: const InputDecoration(
                    labelText: 'Service firm name',
                    helperText:
                        'Printed on each sticker so a customer knows whose tag '
                        'it is. It is never inside the QR code.',
                    helperMaxLines: 3,
                  ),
                  onSubmitted: store.setFirmName,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => store.setFirmName(_firmName!.text),
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Sticker sheet',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tags.isEmpty
                      ? 'No assets registered yet, so there is nothing to '
                            'print.'
                      : 'A printable sheet for all ${tags.length} asset(s): '
                            'cut on the dashed lines and stick one on each '
                            'unit. Open the file and use your browser\'s '
                            'Print. It fetches nothing, so it prints the same '
                            'with no signal.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: tags.isEmpty
                      ? null
                      : () => _hand(
                          text: stickerSheetHtml(
                            tags,
                            firmName: register.firmName,
                          ),
                          fileName: stickerSheetFileName,
                          mimeType: 'text/html',
                          subject: 'Asset tag stickers',
                          advice:
                              'Save it as a .html file and open it in a '
                              'browser to print.',
                        ),
                  child: const Text('Sticker sheet for every asset'),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Take a copy',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'There is no automatic backup. If this device is lost, '
                  'wiped or reset, the register goes with it.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: register.entries.isEmpty
                      ? null
                      : () => _hand(
                          text: registerCsv(register),
                          fileName: registerCsvFileName,
                          mimeType: 'text/csv',
                          subject: 'Asset register',
                          advice:
                              'Paste it into a spreadsheet and save it as '
                              'CSV.',
                        ),
                  child: const Text('Register as a spreadsheet (CSV)'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: register.entries.isEmpty
                      ? null
                      : () => _hand(
                          text: backupJson(register),
                          fileName: backupJsonFileName,
                          mimeType: 'application/json',
                          subject: 'Asset register backup',
                          advice: 'Save it somewhere you will find it again.',
                        ),
                  child: const Text('Full backup (JSON)'),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Register integrity',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                NoticeBox(
                  chain.headline,
                  level: chain.needsAttention
                      ? FindingLevel.severe
                      : FindingLevel.notice,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Head hash',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                SelectableText(
                  chain.headHash,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                const SizedBox(height: 12),
                Text(
                  'Every entry carries the sha256 of the entry before it and a '
                  'sha256 of its own contents, under the canonical form '
                  '"$assetEntryCanonicalV1". Checking re-walks the whole chain '
                  'and names the entry that breaks. What it cannot catch is '
                  'entries deleted from the end: nothing inside the register '
                  'records how long it should be. Send customers the service '
                  'receipt regularly - it carries the entry count and this '
                  'hash, and once they hold those, a shorter register is '
                  'visibly a different register.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Where this lives, and who can read it',
            child: Text(
              'One JSON document in this app\'s own storage on this device. '
              'Anyone who can unlock this device and open this app can read '
              'all of it - every customer name, every address you typed, every '
              'fault - and so can anyone holding a full backup of the device. '
              'Nobody else: there is no account, no server, no sync and no '
              'analytics, and the app makes no network calls at all. The QR '
              'codes carry only an opaque tag, so a sticker photographed in a '
              'lobby gives a stranger nothing.',
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Delete everything',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const NoticeBox(
                  'The only destructive button in this app. Individual entries '
                  'cannot be deleted at all - the register is append-only.',
                  level: FindingLevel.warning,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _deleteEverything,
                  child: const Text('Delete the whole register'),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          Text(
            'Part of Open MSME. Contracts and visit schedules live in '
            'amc-renewal-revenue-engine, van stock in '
            'service-van-parts-inventory, and per-site checklists in '
            'inspection-checklist-app. This tool owns one thing: the asset '
            'record and its service history.',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
