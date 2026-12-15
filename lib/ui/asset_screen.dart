import 'package:flutter/material.dart';

import '../data/handover.dart';
import '../domain/asset.dart';
import '../domain/dates.dart';
import '../domain/export.dart';
import '../domain/history.dart';
import '../domain/tag.dart';
import '../domain/warranty.dart';
import 'app_scope.dart';
import 'asset_form_screen.dart';
import 'log_service_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// What a scan reveals: the asset, its warranty position, what is still open,
/// and every visit anybody has written up against it.
class AssetScreen extends StatelessWidget {
  const AssetScreen({required this.assetTag, super.key});

  final String assetTag;

  Future<void> _shareReceipt(BuildContext context, AssetView view) async {
    final store = AssetScope.read(context);
    final text = serviceReceiptText(
      store.register,
      view,
      ServiceDate.from(DateTime.now()),
    );
    final result = await handOver(
      text: text,
      fileName: receiptFileName,
      mimeType: 'text/plain',
      subject: 'Asset service history',
      clipboardAdvice:
          'Paste it into an email or a message to the customer. Keep the '
          'entry count and head hash at the bottom: that is what makes a '
          'deleted entry visible later.',
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
  }

  @override
  Widget build(BuildContext context) {
    final store = AssetScope.of(context);
    final view = store.view(assetTag);

    if (view == null) {
      // The tag was in the register when this screen opened and is not now:
      // the only way that happens is "delete all data". Said plainly rather
      // than shown as an empty asset.
      return Scaffold(
        appBar: AppBar(title: Text(prettyTag(assetTag))),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: NoticeBox(
            'This register no longer has an asset with this tag. Nothing is '
            'being shown because there is nothing to show - this is not an '
            'asset with an empty history.',
            level: FindingLevel.severe,
          ),
        ),
      );
    }

    final identity = view.identity;
    final today = ServiceDate.from(DateTime.now());
    final warranty = deriveWarranty(identity, today);
    final findings = findingsFor(view, today);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(prettyTag(assetTag)),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.description_outlined),
            tooltip: 'History for the customer',
            onPressed: () => _shareReceipt(context, view),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          if (view.openIssues.isNotEmpty) ...<Widget>[
            SectionCard(
              title: '${view.openIssues.length} open issue(s) on this asset',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final issue in view.openIssues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoticeBox(
                        'From ${issue.serviceDate.label}'
                        '${issue.technician.isEmpty ? '' : ', ${issue.technician}'}'
                        ': ${issue.text}',
                        level: FindingLevel.severe,
                      ),
                    ),
                ],
              ),
            ),
            SectionCard.gap(),
          ],

          SectionCard(
            title: 'The asset',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                LabelRow('Type', identity?.assetType ?? ''),
                LabelRow('Make', identity?.make ?? ''),
                LabelRow('Model', identity?.model ?? ''),
                LabelRow('Serial number', identity?.serialNumber ?? ''),
                LabelRow('Customer', identity?.customerName ?? ''),
                LabelRow('Where it is', identity?.siteLocation ?? ''),
                LabelRow('Installed', identity?.installDate?.label ?? ''),
                if ((identity?.notes ?? '').trim().isNotEmpty)
                  LabelRow('Notes', identity!.notes),
                const SizedBox(height: 4),
                Text(
                  'Registered ${stampLabel(view.registeredAt)}'
                  '${view.identityRevisions > 0 ? ', corrected ${view.identityRevisions} time(s) since' : ''}.',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: identity == null
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AssetFormScreen(
                              assetTag: assetTag,
                              revising: identity,
                              supersedesId: view.identityEntryId,
                            ),
                          ),
                        ),
                  child: const Text('Correct these details'),
                ),
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Warranty',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  warranty.headline,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: switch (warranty.status) {
                      WarrantyStatus.withinTerm => scheme.onSurface,
                      WarrantyStatus.expired => AppTheme.findingInk(
                        FindingLevel.warning,
                        scheme,
                      ),
                      WarrantyStatus.noneRecorded => AppTheme.findingInk(
                        FindingLevel.severe,
                        scheme,
                      ),
                    },
                  ),
                ),
                if (warranty.basis.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    'Worked out from these figures, which somebody here '
                    'entered - not from any manufacturer data in this app:',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final line in warranty.basis)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(line, style: const TextStyle(fontSize: 14)),
                    ),
                ],
                for (final caveat in warranty.caveats) ...<Widget>[
                  const SizedBox(height: 10),
                  NoticeBox(
                    caveat,
                    level: warranty.status == WarrantyStatus.noneRecorded
                        ? FindingLevel.severe
                        : FindingLevel.warning,
                  ),
                ],
              ],
            ),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'Service history',
            child: view.hasNoRecordedHistory
                ? const NoticeBox(
                    emptyHistoryMeaning,
                    level: FindingLevel.severe,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${view.standingVisits.length} visit(s) recorded. '
                        '${view.recordedFaultCount} recorded a fault, '
                        '${view.statedNoFaultCount} state no fault was found, '
                        '${view.faultNotRecordedCount} did not say.',
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final entry in view.visitsNewestFirst)
                        _VisitCard(
                          entry: entry,
                          assetTag: assetTag,
                          superseded: false,
                        ),
                    ],
                  ),
          ),
          SectionCard.gap(),

          if (view.correctedVisits.isNotEmpty) ...<Widget>[
            SectionCard(
              title: '${view.correctedVisits.length} corrected visit(s)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'These were replaced by a later entry. They stay in the '
                    'register because the register is append-only: what was '
                    'originally written is part of the record.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final entry in view.correctedVisits.reversed)
                    _VisitCard(
                      entry: entry,
                      assetTag: assetTag,
                      superseded: true,
                    ),
                ],
              ),
            ),
            SectionCard.gap(),
          ],

          SectionCard(
            title: 'What this record does not say',
            child: FindingsList(findings),
          ),
          SectionCard.gap(),

          SectionCard(
            title: 'The sticker',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(child: QrView(payload: qrPayloadFor(assetTag))),
                const SizedBox(height: 10),
                Center(
                  child: SelectableText(
                    qrPayloadFor(assetTag),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'That string above is everything the code carries. Not the '
                  'model, not the customer, not the address, not one line of '
                  'this history. A sticker on a unit in a lobby is visible to '
                  'everybody who walks past, so it holds a key and the record '
                  'stays in the app. Print the sheet from settings.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LogServiceScreen(assetTag: assetTag),
          ),
        ),
        icon: const Icon(Icons.build_outlined),
        label: const Text('Log a visit'),
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({
    required this.entry,
    required this.assetTag,
    required this.superseded,
  });

  final AssetEntry entry;
  final String assetTag;
  final bool superseded;

  @override
  Widget build(BuildContext context) {
    final s = entry.service!;
    final scheme = Theme.of(context).colorScheme;
    final store = AssetScope.of(context);
    final register = store.register;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (superseded)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'SUPERSEDED BY A LATER ENTRY',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.findingInk(FindingLevel.warning, scheme),
                ),
              ),
            ),
          Text(
            '${s.serviceDate.label}  ${s.visitKind.label}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            'Entry ${register.serialOf(entry.id)}, recorded '
            '${stampLabel(entry.recordedAt)}'
            '${s.technician.trim().isEmpty ? '' : ' by ${s.technician.trim()}'}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          if (entry.isLate)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'WRITTEN UP ${entry.daysLate} DAY(S) AFTER THE VISIT',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.findingInk(FindingLevel.warning, scheme),
                ),
              ),
            ),
          const SizedBox(height: 8),
          _StateLine(
            label: 'Fault',
            status: s.faultStatus,
            recorded: s.faultFound,
            statedNone: s.faultNilReason,
            notRecordedText:
                'NOT RECORDED. This is not a record that there was no fault.',
            statedNonePrefix: 'None found. ',
          ),
          _StateLine(
            label: 'Work',
            status: s.workStatus,
            recorded: s.workDone,
            statedNone: s.workNilReason,
            notRecordedText:
                'NOT RECORDED. This is not a record that nothing was needed.',
            statedNonePrefix: 'None done, because ',
          ),
          if (s.partsUsed.isNotEmpty) _Line('Parts', s.partsUsed.join('; ')),
          _Line('Charged as', s.chargeBasis.label),
          if (s.openIssue.trim().isNotEmpty)
            _Line('Left open', s.openIssue.trim()),
          if (s.resolvesIssueOfEntryId != null)
            _Line(
              'Closed',
              'the issue raised in entry '
                  '${register.serialOf(s.resolvesIssueOfEntryId!)}'
                  '${s.resolutionNote.trim().isEmpty ? '' : ': ${s.resolutionNote.trim()}'}',
            ),
          if (s.notes.trim().isNotEmpty) _Line('Notes', s.notes.trim()),
          if (entry.supersedesId != null)
            _Line(
              'Corrects',
              'entry ${register.serialOf(entry.supersedesId!)}'
                  '${entry.supersedeReason.trim().isEmpty ? '' : ', because ${entry.supersedeReason.trim()}'}',
            ),
          if (!superseded) ...<Widget>[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      LogServiceScreen(assetTag: assetTag, correcting: entry),
                ),
              ),
              child: const Text('Correct this visit'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: RichText(
      text: TextSpan(
        style: DefaultTextStyle.of(context).style.copyWith(fontSize: 14),
        children: <TextSpan>[
          TextSpan(
            text: '$label: ',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          TextSpan(text: value),
        ],
      ),
    ),
  );
}

/// One of the three-state fields, rendered so silence cannot read as a clean
/// bill.
class _StateLine extends StatelessWidget {
  const _StateLine({
    required this.label,
    required this.status,
    required this.recorded,
    required this.statedNone,
    required this.notRecordedText,
    required this.statedNonePrefix,
  });

  final String label;
  final Recorded status;
  final String recorded;
  final String statedNone;
  final String notRecordedText;
  final String statedNonePrefix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (text, ink, bold) = switch (status) {
      Recorded.recorded => (recorded.trim(), scheme.onSurface, false),
      Recorded.statedNone => (
        '$statedNonePrefix${statedNone.trim()}',
        scheme.onSurface,
        false,
      ),
      Recorded.notRecorded => (
        notRecordedText,
        AppTheme.findingInk(FindingLevel.warning, scheme),
        true,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: RichText(
        text: TextSpan(
          style: DefaultTextStyle.of(context).style.copyWith(fontSize: 14),
          children: <TextSpan>[
            TextSpan(
              text: '$label: ',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            TextSpan(
              text: text,
              style: TextStyle(
                color: ink,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
