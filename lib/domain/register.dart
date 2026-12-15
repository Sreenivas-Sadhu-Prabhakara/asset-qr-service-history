/// The register of asset and service entries, and the hash chain over it.
///
/// ## What the chain is
///
/// Every entry stores the `sha256` of the entry before it (`prevHash`) and the
/// `sha256` of its own canonical form, which includes that `prevHash`
/// (`entryHash`). Changing one character of one entry changes its own hash,
/// which no longer matches the recomputed one, and also breaks the link every
/// later entry depends on. [verifyRegisterChain] re-walks the whole chain and
/// **names the entry where it breaks**.
///
/// ## What the chain is not
///
/// It proves that the register has not been *altered or reordered* since it
/// was written. It does not prove:
///
/// * **Tail truncation.** Deleting the last few entries leaves a chain that
///   verifies perfectly, because nothing inside the register records how long
///   it ought to be. The defence is outside the register: the service receipt
///   carries the head hash and the entry count at the moment it was produced,
///   so a customer holding last quarter's receipt can see that this
///   quarter's register is shorter or has a different head.
/// * **Authorship.** There is no key and no signature. Anyone with the app and
///   the device could rebuild a register from scratch with a consistent chain.
///   What they cannot do is quietly change one entry that somebody already
///   holds a hash of.
/// * **Truth.** An intact chain over a service record that lies is an intact
///   chain over a lie. The chain protects the record, not the facts.
///
/// ## Canonical form and its version tag
///
/// The string that gets hashed is tagged with [assetEntryCanonicalV1]. Each
/// entry stores the version it was hashed under and is always re-hashed under
/// that version, so adding a field in a future `-v2` form leaves every chain
/// written under `-v1` verifying exactly as before. An entry stored under a
/// version this build does not know is reported as **unverifiable**, never as
/// intact.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'asset.dart';

/// What the first entry's `prevHash` is. A fixed, tagged string rather than an
/// empty one, so an entry can never be re-pointed at the genesis by having its
/// `prevHash` blanked.
const String chainGenesis = 'assetqr-chain-genesis-v1';

/// Every entry ever written on this device, in filing order.
///
/// Immutable. The only change it has is [appended]: there is no update and no
/// delete, by design.
class Register {
  const Register({this.firmName = '', this.entries = const <AssetEntry>[]});

  static const Register empty = Register();

  /// The service firm's own name, for the top of a printed sticker sheet or
  /// receipt. Not part of any entry and not in the chain.
  final String firmName;

  /// **Filing order**, oldest first. This is the chain's order and it is never
  /// re-sorted: a chain that is re-sorted is a chain that is broken.
  final List<AssetEntry> entries;

  // ------------------------------------------------------------- queries

  AssetEntry? entryById(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Every entry for one asset, in filing order.
  List<AssetEntry> entriesFor(String assetTag) =>
      entries.where((e) => e.assetTag == assetTag).toList();

  /// Whether the register has ever heard of this tag.
  ///
  /// A scan of a tag that is not here is a **miss**, and the UI says so
  /// loudly. It is never rendered as an asset with an empty history.
  bool knowsTag(String assetTag) => entries.any((e) => e.assetTag == assetTag);

  /// Every tag in the register, in the order the assets were registered.
  List<String> get assetTags {
    final out = <String>[];
    for (final e in entries) {
      if (e.kind == EntryKind.assetRegistered && !out.contains(e.assetTag)) {
        out.add(e.assetTag);
      }
    }
    return out;
  }

  /// The ids an entry somewhere says it supersedes.
  Set<String> get supersededIds {
    final out = <String>{};
    for (final e in entries) {
      final target = e.supersedesId;
      if (target != null && target.isNotEmpty) out.add(target);
    }
    return out;
  }

  /// The hash of the last entry, or [chainGenesis] when the register is empty.
  /// This is the value worth handing to a customer: it changes whenever
  /// anything in the register changes, including an entry being added.
  String get headHash =>
      entries.isEmpty ? chainGenesis : entries.last.entryHash;

  /// 1-based position in the register, or 0 when not present.
  int serialOf(String id) {
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].id == id) return i + 1;
    }
    return 0;
  }

  // ------------------------------------------------------------ mutation

  /// Appends one entry. The only shape of change the register has.
  Register appended(AssetEntry entry) =>
      Register(firmName: firmName, entries: <AssetEntry>[...entries, entry]);

  Register withFirmName(String name) =>
      Register(firmName: name, entries: entries);

  // ------------------------------------------------------------- storage

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 1,
    'firmName': firmName,
    'entries': entries.map((e) => e.toJson()).toList(),
  };

  static Register fromJson(Object? raw) {
    if (raw is! Map) return Register.empty;
    final entries = <AssetEntry>[];
    final rawEntries = raw['entries'];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        final parsed = AssetEntry.fromJson(item);
        if (parsed != null && entries.every((e) => e.id != parsed.id)) {
          entries.add(parsed);
        }
      }
    }
    return Register(
      firmName: raw['firmName'] is String ? raw['firmName'] as String : '',
      entries: entries,
    );
  }
}

// ---------------------------------------------------------------- the chain

/// One field of the canonical form.
///
/// Length-prefixed and escaped, so no two different entries can produce the
/// same canonical string by having a value that contains a separator.
String _f(String key, Object? value) {
  final text = value == null ? '' : '$value';
  final escaped = text.replaceAll(r'\', r'\\').replaceAll('\n', r'\n');
  return '$key:${escaped.length}:$escaped\n';
}

String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();

/// The exact bytes that get hashed for an entry under `assetqr-entry-v1`.
///
/// **Do not change this function.** A future field goes into a new
/// `_canonicalV2` with its own version tag; entries written under v1 keep
/// hashing through this one, so old chains keep verifying. That is the whole
/// reason the version tag exists.
String _canonicalV1(AssetEntry e, String prevHash) {
  final b = StringBuffer()
    ..write(_f('form', assetEntryCanonicalV1))
    ..write(_f('prev', prevHash))
    ..write(_f('id', e.id))
    ..write(_f('assetTag', e.assetTag))
    ..write(_f('kind', e.kind.code))
    ..write(_f('recordedAt', e.recordedAt.toUtc().toIso8601String()))
    ..write(_f('recordedBy', e.recordedBy))
    ..write(_f('supersedes', e.supersedesId ?? ''))
    ..write(_f('supersedeReason', e.supersedeReason));

  final identity = e.identity;
  b.write(_f('hasIdentity', identity == null ? 'no' : 'yes'));
  if (identity != null) {
    b
      ..write(_f('assetType', identity.assetType))
      ..write(_f('make', identity.make))
      ..write(_f('model', identity.model))
      ..write(_f('serialNumber', identity.serialNumber))
      ..write(_f('customerName', identity.customerName))
      ..write(_f('siteLocation', identity.siteLocation))
      ..write(_f('installDate', identity.installDate?.iso ?? 'none'))
      ..write(_f('identityNotes', identity.notes));
    final w = identity.warranty;
    b.write(_f('hasWarranty', w == null ? 'no' : 'yes'));
    if (w != null) {
      b
        ..write(_f('warrantyMonths', w.months))
        ..write(_f('warrantyStart', w.startDate.iso))
        ..write(_f('warrantyStartBasis', w.startBasis))
        ..write(_f('warrantySource', w.source))
        ..write(_f('warrantyCovers', w.covers));
    }
  }

  final s = e.service;
  b.write(_f('hasService', s == null ? 'no' : 'yes'));
  if (s != null) {
    b
      ..write(_f('serviceDate', s.serviceDate.iso))
      ..write(_f('visitKind', s.visitKind.code))
      ..write(_f('technician', s.technician))
      ..write(_f('faultStatus', s.faultStatus.code))
      ..write(_f('faultFound', s.faultFound))
      ..write(_f('faultNilReason', s.faultNilReason))
      ..write(_f('workStatus', s.workStatus.code))
      ..write(_f('workDone', s.workDone))
      ..write(_f('workNilReason', s.workNilReason))
      ..write(_f('partCount', s.partsUsed.length));
    for (final part in s.partsUsed) {
      b.write(_f('part', part));
    }
    b
      ..write(_f('chargeBasis', s.chargeBasis.code))
      ..write(_f('openIssue', s.openIssue))
      ..write(_f('resolves', s.resolvesIssueOfEntryId ?? ''))
      ..write(_f('resolutionNote', s.resolutionNote))
      ..write(_f('serviceNotes', s.notes));
  }
  return b.toString();
}

/// The canonical forms this build knows how to hash, by version tag.
const Set<String> knownCanonicalVersions = <String>{assetEntryCanonicalV1};

/// The hash an entry should carry, given the hash before it.
///
/// Throws [ArgumentError] for a canonical version this build does not know, so
/// a caller cannot get a plausible-looking hash out of an unknown form.
String hashForEntry(AssetEntry entry, String prevHash) {
  if (entry.canonicalVersion != assetEntryCanonicalV1) {
    throw ArgumentError.value(
      entry.canonicalVersion,
      'canonicalVersion',
      'this build only knows $assetEntryCanonicalV1',
    );
  }
  return sha256Hex(_canonicalV1(entry, prevHash));
}

/// How a chain came out.
enum ChainStatus {
  /// Nothing written yet. Not a pass and not a failure.
  empty,

  /// Every entry re-hashes to the hash it carries, and every link matches.
  intact,

  /// An entry does not match. [ChainVerification.brokenIndex] says which.
  broken,

  /// At least one entry was written under a canonical form this build does not
  /// know, so this build cannot say whether it is intact. **Never reported as
  /// intact**, because "I cannot check" is not "it is fine".
  unverifiable,
}

/// The result of re-walking the chain.
class ChainVerification {
  const ChainVerification({
    required this.status,
    required this.entryCount,
    required this.headHash,
    this.brokenIndex,
    this.brokenId,
    this.brokenTag,
    this.reason = '',
  });

  final ChainStatus status;
  final int entryCount;

  /// The hash of the last entry as stored.
  final String headHash;

  /// 0-based position of the first entry that does not check out.
  final int? brokenIndex;

  /// Its id, so it can be opened and looked at.
  final String? brokenId;

  /// The asset it belongs to.
  final String? brokenTag;

  final String reason;

  bool get isIntact => status == ChainStatus.intact;

  /// Anything a person must be told about, loudly.
  bool get needsAttention =>
      status == ChainStatus.broken || status == ChainStatus.unverifiable;

  /// One line for the top of a screen or a printed receipt.
  String get headline => switch (status) {
    ChainStatus.empty => 'Nothing recorded yet on this device.',
    ChainStatus.intact =>
      'Chain intact across $entryCount entries. Head ${shortHash(headHash)}.',
    ChainStatus.broken =>
      'CHAIN BROKEN at entry ${(brokenIndex ?? 0) + 1} of $entryCount '
          '(asset ${brokenTag ?? 'unknown'}): $reason',
    ChainStatus.unverifiable =>
      'CHAIN CANNOT BE VERIFIED by this version of the app at entry '
          '${(brokenIndex ?? 0) + 1} of $entryCount: $reason',
  };
}

/// The first 12 characters of a hash, for printing. Enough to compare by eye;
/// the full hash is in the backup and on the receipt.
String shortHash(String hash) =>
    hash.length <= 12 ? hash : hash.substring(0, 12);

/// Re-walks the whole chain and names the first entry that does not check out.
///
/// Three different failures, all reported as failures:
/// * the stored `prevHash` does not match the previous entry's hash (an entry
///   was removed from the middle, inserted, or the order changed);
/// * the recomputed hash does not match the stored `entryHash` (the content of
///   that entry changed after it was written);
/// * the entry was written under a canonical form this build does not know.
ChainVerification verifyRegisterChain(Register register) {
  final entries = register.entries;
  if (entries.isEmpty) {
    return const ChainVerification(
      status: ChainStatus.empty,
      entryCount: 0,
      headHash: chainGenesis,
    );
  }

  var prev = chainGenesis;
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];

    if (!knownCanonicalVersions.contains(e.canonicalVersion)) {
      return ChainVerification(
        status: ChainStatus.unverifiable,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: e.id,
        brokenTag: e.assetTag,
        reason:
            'it was written in canonical form "${e.canonicalVersion}", which '
            'this build does not know how to hash',
      );
    }

    if (e.prevHash != prev) {
      return ChainVerification(
        status: ChainStatus.broken,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: e.id,
        brokenTag: e.assetTag,
        reason:
            'it points back at ${shortHash(e.prevHash)} but the entry before '
            'it hashes to ${shortHash(prev)}, so an entry was removed, '
            'inserted or moved',
      );
    }

    final expected = hashForEntry(e, prev);
    if (e.entryHash != expected) {
      return ChainVerification(
        status: ChainStatus.broken,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: e.id,
        brokenTag: e.assetTag,
        reason:
            'its contents hash to ${shortHash(expected)} but it carries '
            '${shortHash(e.entryHash)}, so this entry was changed after it '
            'was written',
      );
    }

    prev = e.entryHash;
  }

  return ChainVerification(
    status: ChainStatus.intact,
    entryCount: entries.length,
    headHash: register.headHash,
  );
}
