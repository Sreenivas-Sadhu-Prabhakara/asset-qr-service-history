/// One asset, as the register knows it, plus everything a technician standing
/// in front of it needs to be told.
///
/// Nothing here is stored. Every value is **derived by replaying the entries**
/// for one tag in filing order: the identity that currently stands, the visits
/// that have not been corrected, the issues still open, and the findings. A
/// stored running summary would be a second copy of the truth that could drift
/// from the chain, and the chain is the thing a claim rests on.
///
/// ## The distinction this file exists for
///
/// **"No service history recorded" is not "this asset has had no faults."**
/// An asset with an empty history is one nobody has written anything about in
/// this app. It may have been breaking down monthly for three years under
/// another firm's contract. On a repeat visit that difference is the whole
/// point, so the empty case is a loud [FindingLevel.severe] prompt to go and
/// find out, never a quiet blank.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'asset.dart';
import 'dates.dart';
import 'register.dart';
import 'warranty.dart';

/// Whether anything has been written about this asset's service.
enum HistoryState {
  /// Not one visit has been logged. **Not** a record that there were no
  /// faults.
  noneRecorded,

  /// At least one visit stands in the register.
  recorded,
}

/// The sentence that goes wherever an empty history is shown. Held in one
/// place so the app, the receipt and the tests cannot drift apart on it.
const String emptyHistoryMeaning =
    'NO SERVICE HISTORY RECORDED. This is NOT a record that this asset has had '
    'no faults. It means nobody has logged a visit against this tag in this '
    'app. The unit may have a history with the customer, with the '
    'manufacturer, or with whoever held the contract before. Ask before you '
    'treat it as healthy.';

/// An issue a past visit left unfinished and no later visit has closed.
class OpenIssue {
  const OpenIssue({
    required this.entryId,
    required this.serviceDate,
    required this.recordedAt,
    required this.text,
    required this.technician,
  });

  /// The entry that raised it.
  final String entryId;

  /// The day the visit that raised it says it happened.
  final ServiceDate serviceDate;

  /// When that entry went into the register.
  final DateTime recordedAt;

  final String text;
  final String technician;

  /// How many days it has been open as at [today].
  int ageInDays(ServiceDate today) => serviceDate.daysUntil(today);
}

/// How serious a finding is.
enum FindingLevel { severe, warning, notice }

/// One thing the app has to say about this asset, in the words it says it in.
class Finding {
  const Finding(this.level, this.text);

  final FindingLevel level;
  final String text;
}

/// One asset, replayed out of the register.
class AssetView {
  AssetView._({
    required this.assetTag,
    required this.identity,
    required this.identityEntryId,
    required this.identityRevisions,
    required this.registeredAt,
    required this.serviceEntries,
    required this.standingVisits,
    required this.correctedVisits,
    required this.openIssues,
  });

  /// Replays every entry for [assetTag]. Returns null when the register has
  /// never heard of the tag - which the caller must surface as a **miss**, not
  /// as an asset with an empty record.
  static AssetView? of(Register register, String assetTag) {
    final entries = register.entriesFor(assetTag);
    if (entries.isEmpty) return null;

    final superseded = register.supersededIds;

    AssetIdentity? identity;
    var identityEntryId = '';
    var identityCount = 0;
    DateTime? registeredAt;
    final services = <AssetEntry>[];

    for (final e in entries) {
      switch (e.kind) {
        case EntryKind.assetRegistered:
          registeredAt ??= e.recordedAt;
          identityCount++;
          if (!superseded.contains(e.id)) {
            identity = e.identity;
            identityEntryId = e.id;
          }
        case EntryKind.identityRevised:
          identityCount++;
          if (!superseded.contains(e.id)) {
            identity = e.identity;
            identityEntryId = e.id;
          }
        case EntryKind.service:
          services.add(e);
      }
    }

    final standing = services.where((e) => !superseded.contains(e.id)).toList();
    final corrected = services.where((e) => superseded.contains(e.id)).toList();

    // An issue is open until a later standing visit names the entry that
    // raised it.
    final closed = <String>{
      for (final e in standing)
        if (e.service?.resolvesIssueOfEntryId != null)
          e.service!.resolvesIssueOfEntryId!,
    };
    final open = <OpenIssue>[
      for (final e in standing)
        if ((e.service?.openIssue.trim().isNotEmpty ?? false) &&
            !closed.contains(e.id))
          OpenIssue(
            entryId: e.id,
            serviceDate: e.service!.serviceDate,
            recordedAt: e.recordedAt,
            text: e.service!.openIssue.trim(),
            technician: e.service!.technician.trim(),
          ),
    ];

    return AssetView._(
      assetTag: assetTag,
      identity: identity,
      identityEntryId: identityEntryId,
      identityRevisions: identityCount - 1,
      registeredAt: registeredAt ?? entries.first.recordedAt,
      serviceEntries: List<AssetEntry>.unmodifiable(services),
      standingVisits: List<AssetEntry>.unmodifiable(standing),
      correctedVisits: List<AssetEntry>.unmodifiable(corrected),
      openIssues: List<OpenIssue>.unmodifiable(open),
    );
  }

  final String assetTag;

  /// The identity statement that currently stands. Null only if every identity
  /// entry has been superseded by something unreadable, which the chain would
  /// already be shouting about.
  final AssetIdentity? identity;

  /// The entry that made that statement.
  final String identityEntryId;

  /// How many times the identity has been corrected since it was registered.
  final int identityRevisions;

  final DateTime registeredAt;

  /// Every service entry for this asset, in filing order, corrections
  /// included.
  final List<AssetEntry> serviceEntries;

  /// The visits that currently stand: filing order, oldest first.
  final List<AssetEntry> standingVisits;

  /// The visits a later entry has superseded. They stay in the register and
  /// stay visible, marked.
  final List<AssetEntry> correctedVisits;

  final List<OpenIssue> openIssues;

  /// Whether anything has been written about this asset's service.
  HistoryState get historyState => standingVisits.isEmpty
      ? HistoryState.noneRecorded
      : HistoryState.recorded;

  bool get hasNoRecordedHistory => historyState == HistoryState.noneRecorded;

  /// Newest visit first, for a screen.
  List<AssetEntry> get visitsNewestFirst {
    final out = List<AssetEntry>.of(standingVisits);
    out.sort((a, b) {
      final byDate = b.service!.serviceDate.compareTo(a.service!.serviceDate);
      if (byDate != 0) return byDate;
      return b.recordedAt.compareTo(a.recordedAt);
    });
    return out;
  }

  /// The most recent standing visit by service date, or null when there is
  /// none.
  AssetEntry? get lastVisit {
    final visits = visitsNewestFirst;
    return visits.isEmpty ? null : visits.first;
  }

  /// How many standing visits recorded a fault.
  ///
  /// **Read this only next to [historyState].** Zero means zero *recorded*
  /// faults, which on an asset with no history means nothing at all.
  int get recordedFaultCount => standingVisits
      .where((e) => e.service!.faultStatus == Recorded.recorded)
      .length;

  /// How many standing visits say in so many words that no fault was found.
  int get statedNoFaultCount => standingVisits
      .where((e) => e.service!.faultStatus == Recorded.statedNone)
      .length;

  /// How many standing visits left the fault field blank.
  int get faultNotRecordedCount => standingVisits
      .where((e) => e.service!.faultStatus == Recorded.notRecorded)
      .length;

  /// Visits written up on a later day than the one they are about.
  List<AssetEntry> get lateVisits =>
      standingVisits.where((e) => e.isLate).toList();
}

/// Everything the app has to say about [view] as at [today], worst first.
///
/// Every finding here appears in the app *and* on the printed receipt. A
/// caveat the customer cannot see is a caveat that gets argued about later.
List<Finding> findingsFor(AssetView view, ServiceDate today) {
  final out = <Finding>[];
  final identity = view.identity;

  if (view.hasNoRecordedHistory) {
    out.add(const Finding(FindingLevel.severe, emptyHistoryMeaning));
  }

  for (final issue in view.openIssues) {
    final age = issue.ageInDays(today);
    out.add(
      Finding(
        FindingLevel.severe,
        'OPEN from the visit of ${issue.serviceDate.label}'
        '${age > 0 ? ', $age days ago' : ''}'
        '${issue.technician.isEmpty ? '' : ' (${issue.technician})'}: '
        '${issue.text}',
      ),
    );
  }

  final last = view.lastVisit;
  if (last != null) {
    final s = last.service!;
    if (s.faultStatus == Recorded.recorded &&
        s.workStatus != Recorded.recorded) {
      out.add(
        Finding(
          FindingLevel.warning,
          'The last visit (${s.serviceDate.label}) recorded a fault and no '
          'work: "${s.faultFound.trim()}". Nothing says it was put right.',
        ),
      );
    }
    if (s.faultStatus == Recorded.notRecorded) {
      out.add(
        Finding(
          FindingLevel.warning,
          'The last visit (${s.serviceDate.label}) did not record whether a '
          'fault was found. That is silence, not a clean bill.',
        ),
      );
    }
  }

  if (view.faultNotRecordedCount > 0 && view.standingVisits.length > 1) {
    out.add(
      Finding(
        FindingLevel.notice,
        '${view.faultNotRecordedCount} of ${view.standingVisits.length} visits '
        'left the fault field blank, so the fault history is incomplete.',
      ),
    );
  }

  // Does any visit claim warranty that the recorded terms do not support?
  for (final e in view.standingVisits) {
    final s = e.service!;
    if (s.chargeBasis != ChargeBasis.claimedUnderWarranty) continue;
    final verdict = deriveWarranty(identity, s.serviceDate);
    if (verdict.status == WarrantyStatus.withinTerm) continue;
    out.add(
      Finding(
        FindingLevel.warning,
        'The visit of ${s.serviceDate.label} was logged as under warranty, but '
        '${verdict.status == WarrantyStatus.noneRecorded ? 'no warranty terms are recorded for this asset' : 'the recorded term ended ${verdict.expiresOn!.label}'}. '
        'A claim on this visit needs the paperwork checked.',
      ),
    );
  }

  final warranty = deriveWarranty(identity, today);
  if (warranty.status == WarrantyStatus.noneRecorded) {
    out.add(
      Finding(
        FindingLevel.warning,
        'No warranty recorded. ${WarrantyVerdict.noneRecordedMeaning}',
      ),
    );
  } else {
    for (final caveat in warranty.caveats) {
      out.add(Finding(FindingLevel.warning, caveat));
    }
  }

  if (identity != null) {
    if (identity.installDate == null) {
      out.add(
        const Finding(
          FindingLevel.notice,
          'No install date recorded, so the age of the unit is unknown.',
        ),
      );
    }
    if (identity.serialNumber.trim().isEmpty) {
      out.add(
        const Finding(
          FindingLevel.warning,
          'No serial number recorded. A warranty claim is made against the '
          'serial on the rating plate, not against this tag.',
        ),
      );
    }
  }

  final late = view.lateVisits.length;
  if (late > 0) {
    out.add(
      Finding(
        FindingLevel.notice,
        '$late of ${view.standingVisits.length} visits were written up on a '
        'later day than the visit itself. Each one says so on its own line.',
      ),
    );
  }

  if (view.correctedVisits.isNotEmpty) {
    out.add(
      Finding(
        FindingLevel.notice,
        '${view.correctedVisits.length} visit(s) in this history were later '
        'corrected. Both the original and the correction stay in the '
        'register.',
      ),
    );
  }

  if (view.identityRevisions > 0) {
    out.add(
      Finding(
        FindingLevel.notice,
        'The asset details were corrected ${view.identityRevisions} time(s) '
        'since it was registered.',
      ),
    );
  }

  out.sort((a, b) => a.level.index.compareTo(b.level.index));
  return out;
}
