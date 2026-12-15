/// Whether an asset is inside the warranty term **somebody entered for it**.
///
/// This tool ships no warranty data and knows no manufacturer's terms. Terms
/// vary by make, by model, by component and by the invoice a unit was sold
/// under, and a confident wrong answer here costs a service firm a rejected
/// claim or a customer an argument. So the figures are the operator's, the
/// verdict is arithmetic over those figures, and the figures are printed
/// alongside every verdict as its basis.
///
/// Three outcomes, and the first one matters most:
///
/// * **no warranty recorded** - nobody entered any terms. This is *not* a
///   finding that the warranty has lapsed, and nothing in this app says it is.
/// * **within the recorded term**
/// * **past the recorded term**
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'asset.dart';
import 'dates.dart';

/// What the arithmetic came out as.
enum WarrantyStatus {
  /// No terms have been entered for this asset. Says nothing about whether a
  /// warranty exists.
  noneRecorded,

  /// The date asked about falls inside the recorded term.
  withinTerm,

  /// The date asked about falls after the recorded term ended.
  expired,
}

/// A verdict, and every figure it was derived from.
class WarrantyVerdict {
  const WarrantyVerdict({
    required this.status,
    required this.asOf,
    this.terms,
    this.caveats = const <String>[],
  });

  final WarrantyStatus status;

  /// The day the question was asked about: today, or the date of the visit
  /// being logged.
  final ServiceDate asOf;

  /// The operator-entered terms, when there are any.
  final WarrantyTerms? terms;

  /// Things that weaken the verdict, each in the words a customer can be told.
  final List<String> caveats;

  bool get isWithinTerm => status == WarrantyStatus.withinTerm;

  /// The last day of cover, when terms exist.
  ServiceDate? get expiresOn => terms?.expiresOn;

  /// Whole days from [asOf] to the last day of cover. Negative once the term
  /// has ended. Null when there are no terms.
  int? get daysRemaining {
    final end = expiresOn;
    return end == null ? null : asOf.daysUntil(end);
  }

  /// The verdict in one line, in the words the app and a printed receipt use.
  String get headline => switch (status) {
    WarrantyStatus.noneRecorded => 'NO WARRANTY RECORDED for this asset',
    WarrantyStatus.withinTerm =>
      'Within the recorded warranty term on ${asOf.label}',
    WarrantyStatus.expired =>
      'Past the recorded warranty term, which ended ${expiresOn!.label}',
  };

  /// The sentence that must appear wherever [status] is
  /// [WarrantyStatus.noneRecorded], and nowhere else.
  static const String noneRecordedMeaning =
      'This is NOT a record that the warranty has lapsed. Nobody has entered '
      'warranty terms for this asset. Ask the customer for the invoice or the '
      'warranty card, enter the terms, and the app will work the dates out.';

  /// The figures the verdict was derived from, each as one line. Empty when
  /// there are no terms, because then there is no basis and the app says so
  /// instead of inventing one.
  List<String> get basis {
    final t = terms;
    if (t == null) return const <String>[];
    final out = <String>[
      'Term entered: ${monthsLabel(t.months)} (${t.months} months)',
      'Running from: ${t.startDate.label}'
          '${t.startBasis.trim().isEmpty ? '' : ' (${t.startBasis.trim()})'}',
      'Last day of cover: ${t.expiresOn.label}',
      'Compared against: ${asOf.label}',
    ];
    if (t.source.trim().isNotEmpty) {
      out.add('Taken from: ${t.source.trim()}');
    }
    if (t.covers.trim().isNotEmpty) {
      out.add('Stated cover: ${t.covers.trim()}');
    }
    return out;
  }
}

/// The verdict for [identity] as at [asOf].
///
/// [asOf] is the day the question is about: today when a technician is
/// standing in front of the unit, or the service date when a past visit is
/// being read back.
WarrantyVerdict deriveWarranty(AssetIdentity? identity, ServiceDate asOf) {
  final terms = identity?.warranty;
  if (terms == null) {
    return WarrantyVerdict(
      status: WarrantyStatus.noneRecorded,
      asOf: asOf,
      caveats: const <String>[WarrantyVerdict.noneRecordedMeaning],
    );
  }

  final caveats = <String>[];
  if (terms.source.trim().isEmpty) {
    caveats.add(
      'UNVERIFIED: the source of these terms was not recorded, so the length '
      'and the start date cannot be checked against any paperwork. Add the '
      'invoice or warranty card reference before a claim rests on this.',
    );
  }
  if (terms.covers.trim().isEmpty) {
    caveats.add(
      'What the warranty covers was not recorded. "Within the term" here means '
      'only that the date falls inside it - not that this particular fault is '
      'covered. Compressor-only and whole-unit warranties are both common.',
    );
  }
  final installDate = identity?.installDate;
  if (installDate != null && terms.startDate.isBefore(installDate)) {
    caveats.add(
      'The warranty start (${terms.startDate.label}) is before the recorded '
      'install date (${installDate.label}). One of the two is wrong.',
    );
  }

  final end = terms.expiresOn;
  return WarrantyVerdict(
    status: asOf.isAfter(end)
        ? WarrantyStatus.expired
        : WarrantyStatus.withinTerm,
    asOf: asOf,
    terms: terms,
    caveats: caveats,
  );
}
