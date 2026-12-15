/// Getting the register out of the app: a spreadsheet, a full backup, and a
/// receipt for the customer.
///
/// Filenames carry **no identifier**. Not the tag, not the customer, not the
/// site, not the date. An export travels through a file picker, a chat preview
/// and a backup index, all of which show the name to people who were never
/// meant to see the contents.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'asset.dart';
import 'dates.dart';
import 'history.dart';
import 'register.dart';
import 'tag.dart';
import 'warranty.dart';

/// The whole register as one row per entry, oldest first.
const String registerCsvFileName = 'assetqr-register.csv';

/// Every byte the app holds, for keeping somewhere else.
const String backupJsonFileName = 'assetqr-backup.json';

/// One asset's history, for the customer.
const String receiptFileName = 'assetqr-receipt.txt';

/// The printable sticker sheet.
const String stickerSheetFileName = 'assetqr-stickers.html';

String _cell(Object? value) {
  final text = value == null ? '' : '$value';
  if (!text.contains(RegExp('[",\n\r]'))) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _row(List<Object?> cells) => '${cells.map(_cell).join(',')}\r\n';

/// The register as CSV: one row per entry, in filing order, corrections
/// included and marked.
///
/// The chain columns are last so the sheet opens with the service record
/// first, but they are there: a spreadsheet with the hashes in it can be
/// re-verified against the app.
String registerCsv(Register register) {
  final superseded = register.supersededIds;
  final out = StringBuffer()
    ..write(
      _row(const <String>[
        'serial',
        'asset_tag',
        'entry_kind',
        'recorded_at_utc',
        'recorded_by',
        'service_date',
        'days_recorded_after_service',
        'visit_kind',
        'technician',
        'fault_status',
        'fault_found',
        'fault_none_reason',
        'work_status',
        'work_done',
        'work_none_reason',
        'parts_used',
        'charge_basis',
        'open_issue',
        'resolves_entry',
        'resolution_note',
        'asset_type',
        'make',
        'model',
        'serial_number',
        'customer',
        'site_location',
        'install_date',
        'warranty_months',
        'warranty_start',
        'warranty_source',
        'notes',
        'superseded_by_later_entry',
        'supersedes_entry',
        'supersede_reason',
        'entry_id',
        'prev_hash',
        'entry_hash',
        'canonical_form',
      ]),
    );

  for (var i = 0; i < register.entries.length; i++) {
    final e = register.entries[i];
    final s = e.service;
    final a = e.identity;
    final w = a?.warranty;
    out.write(
      _row(<Object?>[
        i + 1,
        e.assetTag,
        e.kind.code,
        e.recordedAt.toUtc().toIso8601String(),
        e.recordedBy,
        s?.serviceDate.iso ?? '',
        s == null ? '' : e.daysLate,
        s?.visitKind.code ?? '',
        s?.technician ?? '',
        s?.faultStatus.code ?? '',
        s?.faultFound ?? '',
        s?.faultNilReason ?? '',
        s?.workStatus.code ?? '',
        s?.workDone ?? '',
        s?.workNilReason ?? '',
        s?.partsUsed.join('; ') ?? '',
        s?.chargeBasis.code ?? '',
        s?.openIssue ?? '',
        s?.resolvesIssueOfEntryId ?? '',
        s?.resolutionNote ?? '',
        a?.assetType ?? '',
        a?.make ?? '',
        a?.model ?? '',
        a?.serialNumber ?? '',
        a?.customerName ?? '',
        a?.siteLocation ?? '',
        a?.installDate?.iso ?? '',
        w?.months ?? '',
        w?.startDate.iso ?? '',
        w?.source ?? '',
        s?.notes ?? a?.notes ?? '',
        superseded.contains(e.id) ? 'yes' : 'no',
        e.supersedesId ?? '',
        e.supersedeReason,
        e.id,
        e.prevHash,
        e.entryHash,
        e.canonicalVersion,
      ]),
    );
  }
  return out.toString();
}

/// Everything, as JSON, for keeping off the device.
String backupJson(Register register) =>
    const JsonEncoder.withIndent('  ').convert(register.toJson());

String _wrap(String text, {int width = 78, String indent = ''}) {
  final lines = <String>[];
  for (final paragraph in text.split('\n')) {
    var line = indent;
    for (final word in paragraph.split(' ')) {
      if (line.trimRight().isNotEmpty &&
          line.length + word.length + 1 > width) {
        lines.add(line.trimRight());
        line = indent;
      }
      line = '$line$word ';
    }
    lines.add(line.trimRight());
  }
  return lines.join('\n');
}

/// One asset's history as plain text, for handing to the customer.
///
/// It ends with the register's entry count and head hash **at the moment it
/// was produced**. That is the only defence against entries being deleted from
/// the end of the register: once the customer holds the count and the head, a
/// register that is later shorter, or that hashes differently, is visibly not
/// the same register. Send one regularly.
String serviceReceiptText(
  Register register,
  AssetView view,
  ServiceDate today, {
  DateTime? producedAt,
}) {
  final identity = view.identity;
  final verdict = deriveWarranty(identity, today);
  final out = StringBuffer()
    ..writeln('ASSET SERVICE HISTORY')
    ..writeln('=====================')
    ..writeln();

  if (register.firmName.trim().isNotEmpty) {
    out.writeln('Service firm: ${register.firmName.trim()}');
  }
  out
    ..writeln('Asset tag:    ${prettyTag(view.assetTag)}')
    ..writeln('Produced:     ${stampLabel(producedAt ?? DateTime.now())}')
    ..writeln();

  if (identity != null) {
    out
      ..writeln('THE ASSET')
      ..writeln('---------')
      ..writeln('Type:      ${identity.assetType}')
      ..writeln(
        'Make/model:'
        ' ${[identity.make, identity.model].where((s) => s.trim().isNotEmpty).join(' ').trim().isEmpty ? 'not recorded' : '${identity.make} ${identity.model}'.trim()}',
      )
      ..writeln(
        'Serial:    ${identity.serialNumber.trim().isEmpty ? 'NOT RECORDED' : identity.serialNumber}',
      )
      ..writeln(
        'Customer:  ${identity.customerName.trim().isEmpty ? 'not recorded' : identity.customerName}',
      )
      ..writeln(
        'Location:  ${identity.siteLocation.trim().isEmpty ? 'not recorded' : identity.siteLocation}',
      )
      ..writeln('Installed: ${identity.installDate?.label ?? 'NOT RECORDED'}')
      ..writeln();
  }

  out
    ..writeln('WARRANTY')
    ..writeln('--------')
    ..writeln(verdict.headline);
  for (final line in verdict.basis) {
    out.writeln('  $line');
  }
  for (final caveat in verdict.caveats) {
    out.writeln(_wrap(caveat, indent: '  '));
  }
  out.writeln();

  out
    ..writeln('SERVICE HISTORY')
    ..writeln('---------------');
  if (view.hasNoRecordedHistory) {
    out
      ..writeln(_wrap(emptyHistoryMeaning))
      ..writeln();
  } else {
    for (final e in view.visitsNewestFirst) {
      final s = e.service!;
      out
        ..writeln(
          '${s.serviceDate.label}  ${s.visitKind.label}'
          '${s.technician.trim().isEmpty ? '' : '  (${s.technician.trim()})'}',
        )
        ..writeln(
          '  Recorded in this register: ${stampLabel(e.recordedAt)}'
          '${e.isLate ? '  [WRITTEN UP ${e.daysLate} DAY(S) LATER]' : ''}',
        );
      out.writeln(switch (s.faultStatus) {
        Recorded.recorded => '  Fault found: ${s.faultFound}',
        Recorded.statedNone =>
          '  Fault found: none, technician states: ${s.faultNilReason}',
        Recorded.notRecorded =>
          '  Fault found: NOT RECORDED (this is not a record that there was '
              'none)',
      });
      out.writeln(switch (s.workStatus) {
        Recorded.recorded => '  Work done:   ${s.workDone}',
        Recorded.statedNone =>
          '  Work done:   none, because ${s.workNilReason}',
        Recorded.notRecorded => '  Work done:   NOT RECORDED',
      });
      if (s.partsUsed.isNotEmpty) {
        out.writeln('  Parts:       ${s.partsUsed.join('; ')}');
      }
      out.writeln('  Charged as:  ${s.chargeBasis.label}');
      if (s.openIssue.trim().isNotEmpty) {
        out.writeln('  Left open:   ${s.openIssue.trim()}');
      }
      if (s.resolvesIssueOfEntryId != null) {
        out.writeln(
          '  Closes the issue from entry '
          '${register.serialOf(s.resolvesIssueOfEntryId!)}'
          '${s.resolutionNote.trim().isEmpty ? '' : ': ${s.resolutionNote.trim()}'}',
        );
      }
      if (s.notes.trim().isNotEmpty) out.writeln('  Notes:       ${s.notes}');
      out.writeln();
    }
  }

  final findings = findingsFor(view, today);
  if (findings.isNotEmpty) {
    out
      ..writeln('WHAT THIS RECORD DOES NOT SAY')
      ..writeln('-----------------------------');
    for (final f in findings) {
      final mark = switch (f.level) {
        FindingLevel.severe => '!!',
        FindingLevel.warning => ' !',
        FindingLevel.notice => '  ',
      };
      out.writeln(_wrap('$mark ${f.text}', indent: '   ').trimLeft());
    }
    out.writeln();
  }

  final chain = verifyRegisterChain(register);
  out
    ..writeln('REGISTER INTEGRITY')
    ..writeln('------------------')
    ..writeln(chain.headline)
    ..writeln(
      'Entries in the register when this was produced: '
      '${chain.entryCount}',
    )
    ..writeln('Head hash: ${chain.headHash}')
    ..writeln()
    ..writeln(
      _wrap(
        'Keep this. The entry count and head hash above are what makes '
        'deletion visible: the register is append-only and every entry is '
        'hashed onto the one before it, but nothing inside it records how long '
        'it ought to be. If a later copy of this register has fewer entries, '
        'or hashes differently against a visit you already hold, it is not the '
        'same register. The chain proves the record was not altered. It does '
        'not prove who wrote it and it does not prove that what it says is '
        'true.',
      ),
    );
  return out.toString();
}
