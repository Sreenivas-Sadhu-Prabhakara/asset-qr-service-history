import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/asset.dart';
import '../domain/dates.dart';
import '../domain/history.dart';
import '../domain/register.dart';
import 'asset_repository.dart';

/// What happened when a draft was offered to the register.
class WriteOutcome {
  const WriteOutcome._({this.entry, this.refusedBecause, this.storageProblem});

  /// The register would not take this draft. [refusedBecause] says why, in
  /// words meant for the person holding the phone.
  const WriteOutcome.refused(String reason) : this._(refusedBecause: reason);

  /// It is in the register. [storageProblem] is non-null when the device would
  /// not keep it, which the screens must show: a service record that only
  /// exists in memory is not a record.
  const WriteOutcome.written(AssetEntry entry, {String? storageProblem})
    : this._(entry: entry, storageProblem: storageProblem);

  final AssetEntry? entry;
  final String? refusedBecause;
  final String? storageProblem;

  bool get wasWritten => entry != null;
  bool get isSafe => wasWritten && storageProblem == null;
}

/// Holds the one register this device has, and is the **only** way anything
/// gets into it.
///
/// Three rules live here and nowhere else, which is what makes them rules:
///
/// * the recording time of every entry comes from the device clock, read
///   inside the write path. No draft has a field for it, so no screen, import
///   or test can supply one;
/// * an entry is appended, hashed into the chain, and never changed again.
///   There is no update and no delete for a written entry, anywhere in the
///   app;
/// * a service entry can only be written against a tag the register already
///   knows. A scan of an unknown tag can never create an asset by accident,
///   because that would turn a mis-scan into a brand new unit with no history.
class AssetStore extends ChangeNotifier {
  AssetStore(this._repository, {Random? random})
    : _register = _repository.load(),
      _random = random ?? Random.secure();

  final AssetRepository _repository;
  final Random _random;

  Register _register;
  Register get register => _register;

  /// Whether the device gave the app anywhere to keep the register.
  bool get isPersistent => _repository.isPersistent;

  /// Set when the stored register would not parse. Writing is blocked while it
  /// is set, so a damaged register is never written over.
  String? get loadProblem => _repository.loadProblem;

  String? _saveProblem;

  /// Set when the last write did not reach the device.
  String? get saveProblem => _saveProblem;

  int _sequence = 0;

  /// Entry ids only have to be unique inside one device's register, so the
  /// clock plus a counter is enough. They carry no customer, site or asset
  /// detail, and they never go on a sticker.
  String newEntryId() {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return 'e-$stamp-$_sequence';
  }

  /// The chain, re-walked now.
  ChainVerification verify() => verifyRegisterChain(_register);

  /// One asset, replayed. Null when the register has never heard of the tag.
  AssetView? view(String assetTag) => AssetView.of(_register, assetTag);

  Future<void> _commit(Register next) async {
    _register = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final problem = ok
        ? null
        : 'This device would not store the last change. Anything written '
              'since the app opened exists only in memory and will be lost.';
    if (problem != _saveProblem) {
      _saveProblem = problem;
      notifyListeners();
    }
  }

  /// Seals an entry: builds it once with an empty hash to compute the hash,
  /// then again with the hash in place. One field list, so the two cannot
  /// drift.
  Future<WriteOutcome> _append(
    AssetEntry Function(String prevHash, String entryHash) build,
  ) async {
    final prevHash = _register.headHash;
    final sealed = build(prevHash, hashForEntry(build(prevHash, ''), prevHash));
    await _commit(_register.appended(sealed));
    return WriteOutcome.written(sealed, storageProblem: _saveProblem);
  }

  // ------------------------------------------------------------ the gate

  /// Registers a new asset and issues it a fresh, opaque tag.
  Future<WriteOutcome> registerAsset(IdentityDraft draft) async {
    final blocked = _repository.loadProblem;
    if (blocked != null) return WriteOutcome.refused(blocked);
    final problem = draft.blockingProblem;
    if (problem != null) return WriteOutcome.refused(problem);
    if (draft.supersedesId != null) {
      return const WriteOutcome.refused(
        'A new asset cannot supersede an entry. Use "correct these details" on '
        'the asset instead.',
      );
    }

    // A fresh tag that nothing in this register already uses. 50 bits of
    // randomness makes a collision vanishingly unlikely; the loop is here so
    // that if one ever happens it is handled rather than silently merging two
    // assets' histories.
    String? tag;
    for (var attempt = 0; attempt < 8; attempt++) {
      final candidate = newAssetTag(_random);
      if (!_register.knowsTag(candidate)) {
        tag = candidate;
        break;
      }
    }
    if (tag == null) {
      return const WriteOutcome.refused(
        'Could not issue a tag that is not already in this register. Nothing '
        'has been written. This should not happen - report it.',
      );
    }
    final issuedTag = tag;

    final recordedAt = DateTime.now();
    final id = newEntryId();
    return _append(
      (prevHash, entryHash) => AssetEntry(
        id: id,
        assetTag: issuedTag,
        kind: EntryKind.assetRegistered,
        recordedAt: recordedAt,
        prevHash: prevHash,
        entryHash: entryHash,
        identity: draft.identity,
        recordedBy: draft.recordedBy.trim(),
      ),
    );
  }

  /// Files a corrected statement of an asset's details.
  ///
  /// The earlier statement stays in the register, marked superseded. This is
  /// the only way the details of an asset change.
  Future<WriteOutcome> reviseIdentity(
    String assetTag,
    IdentityDraft draft,
  ) async {
    final blocked = _repository.loadProblem;
    if (blocked != null) return WriteOutcome.refused(blocked);
    final problem = draft.blockingProblem;
    if (problem != null) return WriteOutcome.refused(problem);

    final view = AssetView.of(_register, assetTag);
    if (view == null) {
      return WriteOutcome.refused(
        'This register has no asset with the tag $assetTag.',
      );
    }
    final supersedesId = draft.supersedesId;
    if (supersedesId == null) {
      return const WriteOutcome.refused(
        'A correction has to name the record it replaces.',
      );
    }
    if (supersedesId != view.identityEntryId) {
      return WriteOutcome.refused(
        'That is not the statement of details that currently stands for this '
        'asset. Reload the asset and correct the one that does.',
      );
    }

    final recordedAt = DateTime.now();
    final id = newEntryId();
    return _append(
      (prevHash, entryHash) => AssetEntry(
        id: id,
        assetTag: assetTag,
        kind: EntryKind.identityRevised,
        recordedAt: recordedAt,
        prevHash: prevHash,
        entryHash: entryHash,
        identity: draft.identity,
        recordedBy: draft.recordedBy.trim(),
        supersedesId: supersedesId,
        supersedeReason: draft.supersedeReason.trim(),
      ),
    );
  }

  /// Logs one visit against an asset the register already knows.
  ///
  /// The recording time is read from the device clock **here**, once, and
  /// nothing the caller passes can influence it.
  Future<WriteOutcome> logService(ServiceDraft draft) async {
    final blocked = _repository.loadProblem;
    if (blocked != null) return WriteOutcome.refused(blocked);
    final problem = draft.blockingProblem;
    if (problem != null) return WriteOutcome.refused(problem);

    final view = AssetView.of(_register, draft.assetTag);
    if (view == null) {
      return WriteOutcome.refused(
        'This register has no asset with the tag ${draft.assetTag}. A visit '
        'cannot be logged against a tag that was never registered: register '
        'the asset first, or check you scanned the right sticker.',
      );
    }

    // The device clock, inside the write path. The one and only source.
    final recordedAt = DateTime.now();
    final today = ServiceDate.from(recordedAt);

    if (draft.service.serviceDate.isAfter(today)) {
      return WriteOutcome.refused(
        'A visit cannot be logged for ${draft.service.serviceDate.label}: that '
        'is later than today (${today.label}) on this device. A service record '
        'is a record of a visit that has happened.',
      );
    }

    final supersedesId = draft.supersedesId;
    if (supersedesId != null) {
      final target = _register.entryById(supersedesId);
      if (target == null ||
          target.kind != EntryKind.service ||
          target.assetTag != draft.assetTag) {
        return const WriteOutcome.refused(
          'This correction names a visit that is not in this asset\'s history.',
        );
      }
      if (_register.supersededIds.contains(supersedesId)) {
        return const WriteOutcome.refused(
          'That visit has already been corrected by a later entry. Correct the '
          'one that currently stands.',
        );
      }
    }

    final resolves = draft.service.resolvesIssueOfEntryId;
    if (resolves != null) {
      final stillOpen = view.openIssues.any((i) => i.entryId == resolves);
      if (!stillOpen) {
        return const WriteOutcome.refused(
          'This visit says it closes an issue that is not open on this asset. '
          'Reload the asset: somebody may have closed it already.',
        );
      }
      if (draft.service.resolutionNote.trim().isEmpty) {
        return const WriteOutcome.refused(
          'Closing an open issue needs a line saying what was done about it. '
          'That line is the answer to "was it ever fixed?".',
        );
      }
    }

    final id = newEntryId();
    return _append(
      (prevHash, entryHash) => AssetEntry(
        id: id,
        assetTag: draft.assetTag,
        kind: EntryKind.service,
        recordedAt: recordedAt,
        prevHash: prevHash,
        entryHash: entryHash,
        service: draft.service,
        recordedBy: draft.recordedBy.trim(),
        supersedesId: supersedesId,
        supersedeReason: draft.supersedeReason.trim(),
      ),
    );
  }

  // ------------------------------------------------- the firm around it

  /// The firm's own name, for the top of a sticker sheet or a receipt. Not an
  /// entry and not in the chain.
  Future<void> setFirmName(String name) =>
      _commit(_register.withFirmName(name.trim()));

  /// Empties the register on this device. There is no copy anywhere else, so
  /// the caller confirms first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _register = Register.empty;
    _saveProblem = null;
    notifyListeners();
  }
}
