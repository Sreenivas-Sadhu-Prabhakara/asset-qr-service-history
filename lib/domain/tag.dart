/// What goes in the QR code, and the sticker sheet it gets printed on.
///
/// ## The sticker carries the key, never the record
///
/// A sticker on an air conditioner in a lobby, on a pump in a car park, on a
/// panel in a stairwell is **physically visible to everyone in the building**:
/// the cleaner, the delivery driver, a tenant's visitor, anybody who walks
/// past with a phone. Whatever the QR code encodes, assume a stranger has
/// read it.
///
/// So it encodes one thing: an opaque asset tag, and the scheme prefix that
/// says which app the tag belongs to. No model, no make, no serial number, no
/// customer name, no site address, no install date, no warranty, no fault
/// history, and no URL that would hand any of those to a web server. The
/// record lives in the technician's app on the technician's phone, keyed by
/// that tag.
///
/// A stranger who photographs a sticker learns that an asset has a tag. A
/// technician who scans it, and has the app and the register, gets the
/// history. That is the whole design, and it is a deliberate trade: the
/// sticker is useless to anybody without the register, including to the
/// technician if they lose the phone.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'asset.dart';
import 'qr.dart';

/// The scheme the QR payload starts with. Versioned so a later payload shape
/// can be told apart from this one, and short because every byte costs modules
/// on a sticker that gets printed small.
const String tagScheme = 'AQS1';

/// The exact string encoded in the QR code for [assetTag].
///
/// `AQS1:7K2M9XQ4PT` and nothing else. Keep it that way: the test in
/// `test/privacy_test.dart` asserts no field of a fully-populated asset
/// appears anywhere in this payload.
String qrPayloadFor(String assetTag) => '$tagScheme:$assetTag';

/// The tag inside a scanned or typed value, or null when there is none.
///
/// Accepts the payload this app writes, and a bare tag typed off the printed
/// sticker. Returns null for anything else - a different app's QR code, a URL,
/// a product barcode - so a foreign scan reads as a **miss** and never as a
/// new or empty asset.
String? readScannedTag(String raw) {
  var text = raw.trim();
  final colon = text.indexOf(':');
  if (colon >= 0) {
    if (text.substring(0, colon).toUpperCase() != tagScheme) return null;
    text = text.substring(colon + 1);
  }
  final tag = normaliseTag(text);
  return isWellFormedTag(tag) ? tag : null;
}

/// Groups a tag into `7K2M-9XQ4-PT` so it can be read off a sticker and typed
/// back without losing your place. Display only; storage and the QR payload
/// use the unhyphenated form.
String prettyTag(String assetTag) {
  final out = StringBuffer();
  for (var i = 0; i < assetTag.length; i += 4) {
    if (i > 0) out.write('-');
    out.write(
      assetTag.substring(i, i + 4 > assetTag.length ? assetTag.length : i + 4),
    );
  }
  return out.toString();
}

/// Escapes text for HTML element content and attribute values.
String htmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// A printable sheet of stickers for [assetTags], as one self-contained HTML
/// document.
///
/// HTML rather than a PDF library, and rather than a fixed-size SVG: the
/// browser already paginates and prints better than a bundled renderer, and
/// the operator can set the paper. The page fetches nothing - no stylesheet,
/// no font, no script, and every QR code is inline SVG - so it prints the same
/// on a laptop with no network.
///
/// [firmName] is printed on each sticker when it is set, so a customer can see
/// whose tag it is and ring the right service desk. **It is the only thing
/// besides the tag that goes on a sticker**, it is never inside the QR
/// payload, and it says nothing about the asset.
String stickerSheetHtml(List<String> assetTags, {String firmName = ''}) {
  final firm = firmName.trim();
  final body = StringBuffer();
  for (final tag in assetTags) {
    final payload = qrPayloadFor(tag);
    body
      ..write('<div class="sticker">')
      ..write('<div class="qr">${QrCode.encode(payload).svg()}</div>')
      ..write('<div class="meta">')
      ..write('<div class="tag">${htmlEscape(prettyTag(tag))}</div>')
      ..write(
        '<div class="hint">Asset tag. Scan in the service app '
        'for this unit\'s history.</div>',
      );
    if (firm.isNotEmpty) {
      body.write('<div class="firm">${htmlEscape(firm)}</div>');
    }
    body.write('</div></div>');
  }

  return '<!doctype html>\n'
      '<html lang="en"><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<title>Asset tag stickers</title>'
      '<style>\n'
      '@page { size: A4; margin: 10mm; }\n'
      'html { background: #f2f2f2; }\n'
      'body { font-family: Helvetica, Arial, sans-serif; color: #000;\n'
      '  background: #fff; margin: 0 auto; padding: 10mm; max-width: 190mm; }\n'
      'h1 { font-size: 14pt; margin: 0 0 2mm; }\n'
      'p.note { font-size: 9pt; color: #444; margin: 0 0 6mm; max-width: 150mm; }\n'
      '.sheet { display: flex; flex-wrap: wrap; gap: 4mm; }\n'
      '.sticker { width: 58mm; height: 30mm; border: 0.3mm dashed #999;\n'
      '  border-radius: 2mm; padding: 2mm; box-sizing: border-box;\n'
      '  display: flex; gap: 2mm; align-items: center;\n'
      '  break-inside: avoid; page-break-inside: avoid; }\n'
      '.qr { width: 26mm; height: 26mm; flex: none; }\n'
      '.qr svg { width: 100%; height: 100%; display: block; }\n'
      '.meta { min-width: 0; }\n'
      '.tag { font-size: 12pt; font-weight: 700; letter-spacing: 0.4pt;\n'
      '  font-family: "Courier New", monospace; }\n'
      '.hint { font-size: 6pt; color: #333; margin-top: 1mm; line-height: 1.2; }\n'
      '.firm { font-size: 7pt; font-weight: 700; margin-top: 1mm; }\n'
      '@media print { html, body { background: #fff; }\n'
      '  body { padding: 0; max-width: none; }\n'
      '  h1, p.note { display: none; } }\n'
      '</style></head><body>'
      '<h1>Asset tag stickers'
      '${firm.isEmpty ? '' : ' - ${htmlEscape(firm)}'}</h1>'
      '<p class="note">Print, cut on the dashed lines and stick one on each '
      'unit. The code carries the tag and nothing else: no model, customer, '
      'address or service history, because anyone in the building can '
      'photograph a sticker. The record stays in the app. This heading does '
      'not print.</p>'
      '<div class="sheet">$body</div>'
      '</body></html>\n';
}
