/// The asset record and the service entries written against it.
///
/// Everything in this file is one of two things:
///
/// * an **entry** in the register - append-only, hashed into a chain, never
///   edited and never deleted. A correction is a new entry that names the one
///   it supersedes.
/// * a **draft** - what a screen builds before the store accepts it. A draft
///   has no recording time and no hash: only `AssetStore` can give it those,
///   which is what stops anything in the app from back-dating a record.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:math';

import 'dates.dart';

/// The version tag the canonical form of an entry is hashed under.
///
/// Every entry stores the version it was hashed with and is always re-hashed
/// under that version, so adding a field in a future `-v2` form leaves chains
/// written under `-v1` verifying exactly as before.
const String assetEntryCanonicalV1 = 'assetqr-entry-v1';

/// The three states any observation in this app can be in.
///
/// The middle one is the whole point of the tool. An empty fault field and
/// "the technician found no fault" are different claims, and on a repeat visit
/// the difference is what the next technician needs. A tool that renders both
/// as a blank line is a tool that quietly turns silence into reassurance.
enum Recorded {
  /// Nobody wrote anything. **Not** a statement that there was none.
  notRecorded('not-recorded'),

  /// Somebody states there was none, and says why they are sure.
  statedNone('stated-none'),

  /// There is something, and it is written below.
  recorded('recorded');

  const Recorded(this.code);

  /// The stable string used in storage and in the hashed canonical form.
  final String code;

  static Recorded fromCode(Object? raw) => switch (raw) {
    'stated-none' => Recorded.statedNone,
    'recorded' => Recorded.recorded,
    // Anything unknown reads as silence, never as a clean bill.
    _ => Recorded.notRecorded,
  };
}

/// Why the technician was in front of the asset.
enum VisitKind {
  installation('installation', 'Installation / commissioning'),
  preventive('preventive', 'Preventive maintenance'),
  breakdown('breakdown', 'Breakdown call'),
  inspection('inspection', 'Inspection only'),
  other('other', 'Other');

  const VisitKind(this.code, this.label);

  final String code;
  final String label;

  static VisitKind fromCode(Object? raw) => VisitKind.values.firstWhere(
    (k) => k.code == raw,
    orElse: () => VisitKind.other,
  );
}

/// Who the technician says is paying for this visit.
///
/// This is a **claim recorded on the visit**, not a verdict. The app derives
/// its own warranty verdict from the operator-entered terms and shows the two
/// side by side, because only the manufacturer's terms decide the second one.
enum ChargeBasis {
  notRecorded('not-recorded', 'Not recorded'),
  claimedUnderWarranty('warranty', 'Technician claims: under warranty'),
  underContract('contract', 'Under AMC contract'),
  chargeable('chargeable', 'Chargeable to customer');

  const ChargeBasis(this.code, this.label);

  final String code;
  final String label;

  static ChargeBasis fromCode(Object? raw) => ChargeBasis.values.firstWhere(
    (b) => b.code == raw,
    orElse: () => ChargeBasis.notRecorded,
  );
}

/// What kind of statement an entry makes.
enum EntryKind {
  /// The asset's identity, the first time it was written down.
  assetRegistered('asset-registered'),

  /// A later statement of the asset's identity, superseding the one before.
  identityRevised('identity-revised'),

  /// One visit.
  service('service');

  const EntryKind(this.code);

  final String code;

  static EntryKind? fromCode(Object? raw) {
    for (final k in EntryKind.values) {
      if (k.code == raw) return k;
    }
    return null;
  }
}

// ------------------------------------------------------------------ tags

/// The alphabet an asset tag is drawn from: Crockford base32 without the
/// letters that get misread off a scratched sticker (I, L, O, U).
const String tagAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// How many characters an asset tag has. 10 characters of a 32-letter
/// alphabet is 50 bits, which is far past any collision a service firm's
/// register will see, and short enough to read out over a phone.
const int tagLength = 10;

/// A fresh, opaque asset tag.
///
/// **Opaque on purpose.** The tag is the only thing on the sticker, and the
/// sticker is on an air conditioner in a lobby where anyone can photograph it.
/// So it is drawn from a secure random source and means nothing: it is not
/// derived from the model, the customer, the serial number, the location or
/// the time of registration, and nothing about the asset can be read back out
/// of it. See `tag.dart` for what goes in the QR code, and the README for why.
String newAssetTag([Random? random]) {
  final rng = random ?? Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < tagLength; i++) {
    buffer.write(tagAlphabet[rng.nextInt(tagAlphabet.length)]);
  }
  return buffer.toString();
}

/// Normalises a tag a person typed or a scanner read: upper case, and the
/// four characters the alphabet leaves out folded onto the ones they are
/// misread as, so `l0ST` finds `10S7`-style tags typed off a sticker.
String normaliseTag(String raw) {
  final out = StringBuffer();
  for (final c in raw.trim().toUpperCase().split('')) {
    final folded = switch (c) {
      'I' || 'L' => '1',
      'O' => '0',
      'U' => 'V',
      _ => c,
    };
    if (tagAlphabet.contains(folded)) out.write(folded);
  }
  return out.toString();
}

/// Whether [tag] is shaped like a tag this app issued.
bool isWellFormedTag(String tag) =>
    tag.length == tagLength && tag.split('').every(tagAlphabet.contains);

// -------------------------------------------------------------- warranty

/// The warranty on an asset, exactly as the operator entered it.
///
/// **This tool knows nothing about any manufacturer's warranty.** Terms vary
/// by make, by model, by component and by the invoice they were sold under,
/// and inventing them would be worse than having none. So every field here
/// comes from a person who read the paperwork, and [source] records which
/// paperwork that was. The app derives a verdict from these figures and always
/// shows them as the basis for it.
class WarrantyTerms {
  const WarrantyTerms({
    required this.months,
    required this.startDate,
    this.startBasis = '',
    this.source = '',
    this.covers = '',
  });

  /// Length of the warranty in whole months, as written on the paperwork.
  final int months;

  /// The day the warranty runs from, as the operator read it off the
  /// paperwork: an invoice date, a commissioning date, a handover date.
  final ServiceDate startDate;

  /// Which of those [startDate] is, in the operator's own words.
  final String startBasis;

  /// Where these figures came from: an invoice number, a warranty card, a
  /// contract clause. Printed as the basis of every verdict.
  final String source;

  /// What the warranty covers, in the operator's words. Compressor-only and
  /// whole-unit warranties are both normal and this tool does not guess.
  final String covers;

  /// The last day of cover: [startDate] plus [months] calendar months.
  ServiceDate get expiresOn => startDate.plusMonths(months);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'months': months,
    'startDate': startDate.iso,
    'startBasis': startBasis,
    'source': source,
    'covers': covers,
  };

  static WarrantyTerms? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final months = raw['months'];
    final start = ServiceDate.parse(
      raw['startDate'] is String ? raw['startDate'] as String : null,
    );
    // Terms without a length or without a start date cannot produce a verdict,
    // so they are not terms. Dropping them makes the asset read "no warranty
    // recorded", which is the honest answer.
    if (months is! int || months < 1 || start == null) return null;
    String str(Object? v) => v is String ? v : '';
    return WarrantyTerms(
      months: months,
      startDate: start,
      startBasis: str(raw['startBasis']),
      source: str(raw['source']),
      covers: str(raw['covers']),
    );
  }
}

// -------------------------------------------------------------- identity

/// What the asset is, as somebody wrote it down.
///
/// Identity is a statement, not a fact the app knows: a technician reads a
/// rating plate in bad light and types what it says. A later visit that finds
/// the plate says something else files a **new** identity statement rather
/// than editing this one, so the register shows that the model was corrected
/// and when.
class AssetIdentity {
  const AssetIdentity({
    required this.assetType,
    this.make = '',
    this.model = '',
    this.serialNumber = '',
    this.customerName = '',
    this.siteLocation = '',
    this.installDate,
    this.warranty,
    this.notes = '',
  });

  /// What it is: `Split AC 1.5 TR`, `Submersible pump 5 HP`, `DB panel`.
  /// Free text, because this tool ships no equipment taxonomy it could get
  /// wrong.
  final String assetType;

  final String make;
  final String model;
  final String serialNumber;

  /// Whose asset it is.
  final String customerName;

  /// Where in the building it is, so the next technician can find it:
  /// `Plant room, basement 2`, `Lobby, Tower B`.
  final String siteLocation;

  /// When it went in, if anyone knows. Null means nobody recorded it, which
  /// the UI says in those words rather than showing a blank.
  final ServiceDate? installDate;

  /// Null means **no warranty recorded**. It does not mean the warranty has
  /// lapsed, and nothing in this app ever says it does.
  final WarrantyTerms? warranty;

  final String notes;

  /// A one-line description for a list. Never shown on a sticker.
  String get summaryLine {
    final parts = <String>[
      if (make.trim().isNotEmpty) make.trim(),
      if (model.trim().isNotEmpty) model.trim(),
    ];
    final made = parts.join(' ');
    return made.isEmpty ? assetType : '$assetType, $made';
  }

  AssetIdentity copyWith({
    String? assetType,
    String? make,
    String? model,
    String? serialNumber,
    String? customerName,
    String? siteLocation,
    ServiceDate? installDate,
    bool clearInstallDate = false,
    WarrantyTerms? warranty,
    bool clearWarranty = false,
    String? notes,
  }) => AssetIdentity(
    assetType: assetType ?? this.assetType,
    make: make ?? this.make,
    model: model ?? this.model,
    serialNumber: serialNumber ?? this.serialNumber,
    customerName: customerName ?? this.customerName,
    siteLocation: siteLocation ?? this.siteLocation,
    installDate: clearInstallDate ? null : (installDate ?? this.installDate),
    warranty: clearWarranty ? null : (warranty ?? this.warranty),
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'assetType': assetType,
    'make': make,
    'model': model,
    'serialNumber': serialNumber,
    'customerName': customerName,
    'siteLocation': siteLocation,
    if (installDate != null) 'installDate': installDate!.iso,
    if (warranty != null) 'warranty': warranty!.toJson(),
    'notes': notes,
  };

  static AssetIdentity? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String str(Object? v) => v is String ? v : '';
    final type = str(raw['assetType']).trim();
    if (type.isEmpty) return null;
    return AssetIdentity(
      assetType: type,
      make: str(raw['make']),
      model: str(raw['model']),
      serialNumber: str(raw['serialNumber']),
      customerName: str(raw['customerName']),
      siteLocation: str(raw['siteLocation']),
      installDate: ServiceDate.parse(
        raw['installDate'] is String ? raw['installDate'] as String : null,
      ),
      warranty: WarrantyTerms.fromJson(raw['warranty']),
      notes: str(raw['notes']),
    );
  }
}

// --------------------------------------------------------------- service

/// One visit, as the technician recorded it.
class ServiceRecord {
  const ServiceRecord({
    required this.serviceDate,
    required this.visitKind,
    this.technician = '',
    this.faultStatus = Recorded.notRecorded,
    this.faultFound = '',
    this.faultNilReason = '',
    this.workStatus = Recorded.notRecorded,
    this.workDone = '',
    this.workNilReason = '',
    this.partsUsed = const <String>[],
    this.chargeBasis = ChargeBasis.notRecorded,
    this.openIssue = '',
    this.resolvesIssueOfEntryId,
    this.resolutionNote = '',
    this.notes = '',
  });

  /// The day the technician says the visit happened. Asserted, and kept apart
  /// from the recording time on the entry around it.
  final ServiceDate serviceDate;

  final VisitKind visitKind;

  /// Who did the work, in their own words. A name, not an account.
  final String technician;

  /// Whether a fault was recorded, stated absent, or simply not written down.
  final Recorded faultStatus;

  /// The fault, when [faultStatus] is [Recorded.recorded].
  final String faultFound;

  /// Why the technician is sure there was no fault, when [faultStatus] is
  /// [Recorded.statedNone]. "Ran it for 20 minutes, cooling 11 degrees, no
  /// alarm" is evidence; an empty box is not.
  final String faultNilReason;

  /// Whether work was recorded, stated as none done, or not written down.
  final Recorded workStatus;

  final String workDone;

  /// Why no work was done: no access, no spare, customer refused.
  final String workNilReason;

  /// Parts fitted, in the technician's words. Stock levels are a different
  /// tool's job; see the README.
  final List<String> partsUsed;

  final ChargeBasis chargeBasis;

  /// Something left unfinished, in the words the next technician needs. Empty
  /// means this visit left nothing open - which is a statement the technician
  /// makes by leaving it empty, and the app says so rather than implying the
  /// asset is now fine.
  final String openIssue;

  /// The id of an earlier service entry whose open issue this visit closes.
  final String? resolvesIssueOfEntryId;

  /// What was actually done about it.
  final String resolutionNote;

  final String notes;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'serviceDate': serviceDate.iso,
    'visitKind': visitKind.code,
    'technician': technician,
    'faultStatus': faultStatus.code,
    'faultFound': faultFound,
    'faultNilReason': faultNilReason,
    'workStatus': workStatus.code,
    'workDone': workDone,
    'workNilReason': workNilReason,
    'partsUsed': partsUsed,
    'chargeBasis': chargeBasis.code,
    'openIssue': openIssue,
    if (resolvesIssueOfEntryId != null) 'resolves': resolvesIssueOfEntryId,
    'resolutionNote': resolutionNote,
    'notes': notes,
  };

  static ServiceRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final date = ServiceDate.parse(
      raw['serviceDate'] is String ? raw['serviceDate'] as String : null,
    );
    if (date == null) return null;
    String str(Object? v) => v is String ? v : '';
    final parts = <String>[];
    final rawParts = raw['partsUsed'];
    if (rawParts is List) {
      for (final p in rawParts) {
        if (p is String && p.trim().isNotEmpty) parts.add(p);
      }
    }
    final resolves = raw['resolves'];
    return ServiceRecord(
      serviceDate: date,
      visitKind: VisitKind.fromCode(raw['visitKind']),
      technician: str(raw['technician']),
      faultStatus: Recorded.fromCode(raw['faultStatus']),
      faultFound: str(raw['faultFound']),
      faultNilReason: str(raw['faultNilReason']),
      workStatus: Recorded.fromCode(raw['workStatus']),
      workDone: str(raw['workDone']),
      workNilReason: str(raw['workNilReason']),
      partsUsed: List<String>.unmodifiable(parts),
      chargeBasis: ChargeBasis.fromCode(raw['chargeBasis']),
      openIssue: str(raw['openIssue']),
      resolvesIssueOfEntryId: resolves is String && resolves.isNotEmpty
          ? resolves
          : null,
      resolutionNote: str(raw['resolutionNote']),
      notes: str(raw['notes']),
    );
  }
}

// ----------------------------------------------------------------- entry

/// One sealed row of the register.
///
/// Immutable, hashed, and never changed after it is written. There is no
/// `copyWith` on purpose.
class AssetEntry {
  const AssetEntry({
    required this.id,
    required this.assetTag,
    required this.kind,
    required this.recordedAt,
    required this.prevHash,
    required this.entryHash,
    this.canonicalVersion = assetEntryCanonicalV1,
    this.identity,
    this.service,
    this.recordedBy = '',
    this.supersedesId,
    this.supersedeReason = '',
  });

  /// Unique inside this device's register. Carries no name and no date.
  final String id;

  /// The opaque tag on the sticker. Every entry for one asset carries the same
  /// one; this is what a scan looks up.
  final String assetTag;

  final EntryKind kind;

  /// The device clock at the moment the entry was appended. Set only by
  /// `AssetStore`; no draft, screen, import or test can supply one.
  final DateTime recordedAt;

  /// The canonical form this entry was hashed under.
  final String canonicalVersion;

  final String prevHash;
  final String entryHash;

  /// Set when [kind] is [EntryKind.assetRegistered] or
  /// [EntryKind.identityRevised].
  final AssetIdentity? identity;

  /// Set when [kind] is [EntryKind.service].
  final ServiceRecord? service;

  /// Who was holding the phone.
  final String recordedBy;

  /// The entry this one replaces. The replaced entry stays in the register,
  /// visibly superseded.
  final String? supersedesId;

  /// Why, in words a reader a year later can use.
  final String supersedeReason;

  /// The calendar day this entry asserts, where it asserts one. An identity
  /// statement asserts no day of its own.
  ServiceDate? get assertedDate => service?.serviceDate;

  /// Whole days between the day the entry asserts and the day it was recorded
  /// on. Zero when it was recorded the same day; positive when later.
  int get daysLate {
    final asserted = assertedDate;
    if (asserted == null) return 0;
    final recordedDay = ServiceDate.from(recordedAt.toLocal());
    final gap = asserted.daysUntil(recordedDay);
    return gap > 0 ? gap : 0;
  }

  bool get isLate => daysLate > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'assetTag': assetTag,
    'kind': kind.code,
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    'canonicalVersion': canonicalVersion,
    'prevHash': prevHash,
    'entryHash': entryHash,
    if (identity != null) 'identity': identity!.toJson(),
    if (service != null) 'service': service!.toJson(),
    'recordedBy': recordedBy,
    if (supersedesId != null) 'supersedes': supersedesId,
    'supersedeReason': supersedeReason,
  };

  /// Reads one entry back.
  ///
  /// Returns null for a row that cannot be placed - and a dropped row makes
  /// the chain verify as **broken** at that point, which is the right outcome:
  /// a register that lost an entry must not look intact.
  static AssetEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String str(Object? v) => v is String ? v : '';
    final id = str(raw['id']);
    final tag = str(raw['assetTag']);
    final kind = EntryKind.fromCode(raw['kind']);
    final recordedAt = DateTime.tryParse(str(raw['recordedAt']));
    if (id.isEmpty || tag.isEmpty || kind == null || recordedAt == null) {
      return null;
    }
    final identity = AssetIdentity.fromJson(raw['identity']);
    final service = ServiceRecord.fromJson(raw['service']);
    // An entry whose payload does not match its kind is not readable, and
    // guessing would put a service visit in the register with no visit in it.
    if (kind == EntryKind.service && service == null) return null;
    if (kind != EntryKind.service && identity == null) return null;
    final supersedes = raw['supersedes'];
    final version = str(raw['canonicalVersion']);
    return AssetEntry(
      id: id,
      assetTag: tag,
      kind: kind,
      recordedAt: recordedAt,
      canonicalVersion: version.isEmpty ? assetEntryCanonicalV1 : version,
      prevHash: str(raw['prevHash']),
      entryHash: str(raw['entryHash']),
      identity: identity,
      service: service,
      recordedBy: str(raw['recordedBy']),
      supersedesId: supersedes is String && supersedes.isNotEmpty
          ? supersedes
          : null,
      supersedeReason: str(raw['supersedeReason']),
    );
  }
}

// ---------------------------------------------------------------- drafts

/// What a screen hands to the store to register an asset or revise its
/// identity. No recording time, no hash, no tag of its own.
class IdentityDraft {
  const IdentityDraft({
    required this.identity,
    this.recordedBy = '',
    this.supersedesId,
    this.supersedeReason = '',
  });

  final AssetIdentity identity;
  final String recordedBy;

  /// Set when this revises an identity already in the register.
  final String? supersedesId;
  final String supersedeReason;

  /// The reason the store would refuse this draft, or null.
  String? get blockingProblem {
    if (identity.assetType.trim().isEmpty) {
      return 'An asset needs to say what it is before it gets a tag, so the '
          'next technician knows what they are looking at.';
    }
    if (supersedesId != null && supersedeReason.trim().isEmpty) {
      return 'A correction has to say what was wrong with the record it '
          'replaces. Both stay in the register, so the reason is what a reader '
          'a year from now will have to go on.';
    }
    return null;
  }
}

/// What a screen hands to the store to log a visit.
class ServiceDraft {
  const ServiceDraft({
    required this.assetTag,
    required this.service,
    this.recordedBy = '',
    this.supersedesId,
    this.supersedeReason = '',
  });

  final String assetTag;
  final ServiceRecord service;
  final String recordedBy;

  /// Set when this corrects a visit already in the register.
  final String? supersedesId;
  final String supersedeReason;

  /// The reason the store would refuse this draft, or null.
  ///
  /// Each of these refuses a record that would read as something it is not.
  String? get blockingProblem {
    final s = service;
    if (s.faultStatus == Recorded.recorded && s.faultFound.trim().isEmpty) {
      return 'The visit says a fault was found but does not say what it was. '
          'The next technician reads that line before they open the unit.';
    }
    if (s.faultStatus == Recorded.statedNone &&
        s.faultNilReason.trim().isEmpty) {
      return 'Saying "no fault found" is a claim this register will carry for '
          'years. Say what was checked and what it showed, so it is evidence '
          'rather than an opinion.';
    }
    if (s.workStatus == Recorded.recorded && s.workDone.trim().isEmpty) {
      return 'The visit says work was done but does not say what work.';
    }
    if (s.workStatus == Recorded.statedNone && s.workNilReason.trim().isEmpty) {
      return 'Say why no work was done - no access, no spare, customer '
          'refused. A blank reads as a visit nobody bothered to write up.';
    }
    if (s.technician.trim().isEmpty) {
      return 'A service record needs the name of whoever did the work. A '
          'warranty claim rests on it.';
    }
    if (supersedesId != null && supersedeReason.trim().isEmpty) {
      return 'A correction has to say what was wrong with the entry it '
          'replaces.';
    }
    return null;
  }
}
