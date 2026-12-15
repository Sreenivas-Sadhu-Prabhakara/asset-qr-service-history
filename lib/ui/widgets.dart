import 'package:flutter/material.dart';

import '../domain/dates.dart';
import '../domain/history.dart';
import '../domain/qr.dart';
import 'theme.dart';

/// A titled block of the page.
class SectionCard extends StatelessWidget {
  const SectionCard({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  static Widget gap() => const SizedBox(height: 14);
}

/// One label and its value.
///
/// A value nobody recorded is never shown as a blank: it reads NOT RECORDED,
/// in the colour the warnings use, because an empty line beside "Serial
/// number" looks like a unit without a serial rather than a record without
/// one.
class LabelRow extends StatelessWidget {
  const LabelRow(
    this.label,
    this.value, {
    this.missingText = 'NOT RECORDED',
    super.key,
  });

  final String label;
  final String value;
  final String missingText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final missing = value.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              missing ? missingText : value.trim(),
              style: TextStyle(
                fontSize: 15,
                fontWeight: missing ? FontWeight.w700 : FontWeight.w500,
                color: missing
                    ? AppTheme.findingInk(FindingLevel.warning, scheme)
                    : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A block of text that must be read, in the colour of its level.
class NoticeBox extends StatelessWidget {
  const NoticeBox(this.text, {this.level = FindingLevel.warning, super.key});

  final String text;
  final FindingLevel level;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = AppTheme.findingInk(level, scheme);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border(left: BorderSide(color: ink, width: 5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.35,
          color: ink,
          fontWeight: level == FindingLevel.severe
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    );
  }
}

/// Everything the app has to say about an asset, worst first.
class FindingsList extends StatelessWidget {
  const FindingsList(this.findings, {super.key});

  final List<Finding> findings;

  @override
  Widget build(BuildContext context) {
    if (findings.isEmpty) {
      // Deliberately not "all clear": the checks are completeness checks over
      // what somebody typed, and saying nothing more than that is the point.
      return const NoticeBox(
        'Every completeness check in this app passed on this record. That '
        'means the form was filled in, not that the asset is healthy.',
        level: FindingLevel.notice,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final f in findings)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Icon(
                    switch (f.level) {
                      FindingLevel.severe => Icons.error_outline,
                      FindingLevel.warning => Icons.warning_amber_outlined,
                      FindingLevel.notice => Icons.info_outline,
                    },
                    size: 18,
                    color: AppTheme.findingInk(f.level, scheme),
                  ),
                ),
                Expanded(
                  child: Text(
                    f.text,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      color: AppTheme.findingInk(f.level, scheme),
                      fontWeight: f.level == FindingLevel.severe
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A calendar day, typed as `YYYY-MM-DD` or picked from the calendar.
///
/// The text is the source of truth, so a date that will not parse is a
/// validation error the technician sees rather than something the app guesses
/// at. `2026-02-30` is rejected, not rolled forward to 2 March.
class DateField extends StatelessWidget {
  const DateField({
    required this.controller,
    required this.label,
    this.optional = true,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final String label;

  /// When true an empty box is allowed and means "not recorded".
  final bool optional;

  final String? helper;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final current = ServiceDate.parse(controller.text);
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null
          ? now
          : DateTime(current.year, current.month, current.day),
      firstDate: DateTime(now.year - 40),
      lastDate: DateTime(now.year + 40),
    );
    if (picked != null) controller.text = ServiceDate.from(picked).iso;
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.datetime,
    decoration: InputDecoration(
      labelText: label,
      hintText: 'YYYY-MM-DD',
      helperText: helper,
      helperMaxLines: 3,
      suffixIcon: IconButton(
        icon: const Icon(Icons.calendar_today_outlined),
        tooltip: 'Pick a date',
        onPressed: () => _pick(context),
      ),
    ),
    validator: (value) {
      final text = (value ?? '').trim();
      if (text.isEmpty) {
        return optional ? null : 'Give a date as YYYY-MM-DD.';
      }
      return ServiceDate.parse(text) == null
          ? 'Not a real date. Use YYYY-MM-DD.'
          : null;
    },
  );
}

/// Draws a QR code on screen from the same encoder the printed sticker uses,
/// with the standard four-module quiet zone.
///
/// Always black on white whatever the theme, because scanners need the
/// contrast.
class QrView extends StatelessWidget {
  const QrView({required this.payload, this.size = 200, super.key});

  /// The exact string encoded. For this app that is always an opaque asset
  /// tag and nothing else.
  final String payload;

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR code carrying the asset tag only',
    image: true,
    child: CustomPaint(
      size: Size.square(size),
      painter: _QrPainter(QrCode.encode(payload).matrix),
    ),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.matrix);

  final List<List<bool>> matrix;

  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.length;
    final cell = size.width / (n + 8);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final dark = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (matrix[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH((c + 4) * cell, (r + 4) * cell, cell, cell),
            dark,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.matrix != matrix;
}
