import 'dart:math';

import 'package:assetqr/domain/asset.dart';
import 'package:assetqr/domain/dates.dart';
import 'package:assetqr/domain/register.dart';

/// A random source that hands out a fixed sequence, so a test can know which
/// tag an asset will be issued.
class FixedRandom implements Random {
  FixedRandom(this.values);

  final List<int> values;
  int _at = 0;

  @override
  int nextInt(int max) {
    final v = values[_at % values.length];
    _at++;
    return v % max;
  }

  @override
  bool nextBool() => nextInt(2) == 0;

  @override
  double nextDouble() => nextInt(1000) / 1000;
}

/// An entry built straight, with its hash computed properly, for tests that
/// need a register that verifies.
///
/// Tests about the write path use `AssetStore` instead; this helper exists for
/// the chain, the receipt and the history checks, which take a register as a
/// given.
AssetEntry sealedEntry({
  required String id,
  required String assetTag,
  required EntryKind kind,
  required DateTime recordedAt,
  required String prevHash,
  AssetIdentity? identity,
  ServiceRecord? service,
  String recordedBy = 'A. Technician',
  String? supersedesId,
  String supersedeReason = '',
  String canonicalVersion = assetEntryCanonicalV1,
}) {
  AssetEntry build(String entryHash) => AssetEntry(
    id: id,
    assetTag: assetTag,
    kind: kind,
    recordedAt: recordedAt,
    canonicalVersion: canonicalVersion,
    prevHash: prevHash,
    entryHash: entryHash,
    identity: identity,
    service: service,
    recordedBy: recordedBy,
    supersedesId: supersedesId,
    supersedeReason: supersedeReason,
  );
  return build(hashForEntry(build(''), prevHash));
}

/// A fully-populated asset: every field set, so a privacy test can look for
/// any of them leaking into a QR payload or a filename.
const AssetIdentity fullIdentity = AssetIdentity(
  assetType: 'Split AC 1.5 TR',
  make: 'Voltas',
  model: '183V Vectra',
  serialNumber: 'VLT9931547',
  customerName: 'Meridian Towers Owners Association',
  siteLocation: 'Lobby, Tower B, Bandra Kurla Complex',
  installDate: ServiceDate(2024, 4, 18),
  warranty: WarrantyTerms(
    months: 60,
    startDate: ServiceDate(2024, 4, 18),
    startBasis: 'commissioning date',
    source: 'Invoice VLT-4471, 5-year compressor warranty',
    covers: 'compressor only',
  ),
  notes: 'Condenser on the terrace, keys with the security desk',
);

/// A visit with something in every field.
ServiceRecord fullService({
  ServiceDate? on,
  Recorded faultStatus = Recorded.recorded,
  String openIssue = 'Gas top-up needed, cylinder not carried',
  String? resolves,
  String resolutionNote = '',
  ChargeBasis chargeBasis = ChargeBasis.chargeable,
}) => ServiceRecord(
  serviceDate: on ?? const ServiceDate(2026, 3, 10),
  visitKind: VisitKind.breakdown,
  technician: 'S. Pillai',
  faultStatus: faultStatus,
  faultFound: faultStatus == Recorded.recorded
      ? 'Low cooling, suction pressure 40 psi'
      : '',
  faultNilReason: faultStatus == Recorded.statedNone
      ? 'Ran 20 minutes, delta T 12 C, no alarm codes'
      : '',
  workStatus: Recorded.recorded,
  workDone: 'Cleaned filters, washed condenser coil',
  partsUsed: const <String>['Filter mesh x2'],
  chargeBasis: chargeBasis,
  openIssue: openIssue,
  resolvesIssueOfEntryId: resolves,
  resolutionNote: resolutionNote,
  notes: 'Customer present',
);

/// A register with one asset and [visits] visits, properly chained.
Register registerWithHistory({
  int visits = 2,
  AssetIdentity identity = fullIdentity,
  String assetTag = '7K2M9XQ4PT',
}) {
  var register = Register.empty.withFirmName('Southern Cooling Services');
  register = register.appended(
    sealedEntry(
      id: 'e-1',
      assetTag: assetTag,
      kind: EntryKind.assetRegistered,
      recordedAt: DateTime(2026, 1, 5, 10, 30),
      prevHash: register.headHash,
      identity: identity,
    ),
  );
  for (var i = 0; i < visits; i++) {
    register = register.appended(
      sealedEntry(
        id: 'e-${i + 2}',
        assetTag: assetTag,
        kind: EntryKind.service,
        recordedAt: DateTime(2026, 3, 10 + i, 16, 45),
        prevHash: register.headHash,
        service: fullService(
          on: ServiceDate(2026, 3, 10 + i),
          openIssue: i == visits - 1
              ? 'Gas top-up needed, cylinder not carried'
              : '',
        ),
      ),
    );
  }
  return register;
}
