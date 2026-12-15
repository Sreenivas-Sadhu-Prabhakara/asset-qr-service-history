/// Calendar dates, kept apart from clock times on purpose.
///
/// A service history has two kinds of date in it and they are not the same
/// kind of thing:
///
/// * the **service date** is a calendar day the technician asserts the visit
///   happened on. It is a [ServiceDate]: a year, a month and a day, with no
///   time and no zone, because "the visit on 10 March" is what a warranty
///   claim or a dispute argues about.
/// * the **recording time** is the instant the device's clock said when the
///   entry was appended to the register. It is a `DateTime`, and only the save
///   path sets it.
///
/// Mixing the two is how back-dating gets in, so they have different types and
/// neither is ever derived from the other.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// A calendar day. No time, no zone.
class ServiceDate implements Comparable<ServiceDate> {
  const ServiceDate(this.year, this.month, this.day);

  /// The calendar day [at] falls on, in [at]'s own zone.
  factory ServiceDate.from(DateTime at) =>
      ServiceDate(at.year, at.month, at.day);

  final int year;
  final int month;
  final int day;

  /// Parses `YYYY-MM-DD`. Returns null for anything else, including a
  /// well-formed string naming a day that does not exist (`2026-02-30`).
  static ServiceDate? parse(String? text) {
    if (text == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    // Round-trip through DateTime so 31 April and 29 February in a common year
    // are rejected rather than silently rolled forward.
    final probe = DateTime(y, mo, d);
    if (probe.year != y || probe.month != mo || probe.day != d) return null;
    return ServiceDate(y, mo, d);
  }

  /// `YYYY-MM-DD`. The storage, hashing and export form.
  String get iso =>
      '$year-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// `10 Mar 2026`. What a person reads.
  String get label => '$day ${_months[month - 1]} $year';

  /// Whole days from this day to [other]; negative when [other] is earlier.
  ///
  /// Counted through `DateTime.utc` so a daylight-saving change inside the
  /// span cannot turn one day into 23 hours and round down.
  int daysUntil(ServiceDate other) {
    final a = DateTime.utc(year, month, day);
    final b = DateTime.utc(other.year, other.month, other.day);
    return b.difference(a).inDays;
  }

  /// This day plus [months] calendar months, with the day of the month clamped
  /// to the length of the target month.
  ///
  /// 31 Jan plus one month is 28 Feb (29 in a leap year), not 2 or 3 March.
  /// Warranty terms are written in months, so the arithmetic has to be in
  /// months; rolling a short month forward would hand the customer days of
  /// cover the manufacturer never gave, or take days away.
  ServiceDate plusMonths(int months) {
    final total = (year * 12 + (month - 1)) + months;
    final y = total ~/ 12;
    final mo = total % 12 + 1;
    // Day 0 of month mo+1 is the last day of month mo.
    final lastDay = DateTime(y, mo + 1, 0).day;
    return ServiceDate(y, mo, day < lastDay ? day : lastDay);
  }

  @override
  int compareTo(ServiceDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  bool isBefore(ServiceDate other) => compareTo(other) < 0;
  bool isAfter(ServiceDate other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is ServiceDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => iso;
}

/// `09:14` from a clock time, for printing next to a recording.
String clockLabel(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:'
    '${at.minute.toString().padLeft(2, '0')}';

/// `10 Mar 2026 09:14` in the device's own zone.
String stampLabel(DateTime at) {
  final local = at.toLocal();
  return '${ServiceDate.from(local).label} ${clockLabel(local)}';
}

/// `3 years 2 months`, `7 months`, `0 months` - a span of whole months in the
/// words a warranty is written in.
String monthsLabel(int months) {
  if (months <= 0) return '0 months';
  final years = months ~/ 12;
  final rest = months % 12;
  final parts = <String>[
    if (years > 0) '$years year${years == 1 ? '' : 's'}',
    if (rest > 0) '$rest month${rest == 1 ? '' : 's'}',
  ];
  return parts.join(' ');
}
