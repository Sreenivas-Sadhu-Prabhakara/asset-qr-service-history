import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// How a finished file left the app.
enum HandoverOutcome {
  /// The system share sheet took it. Where it went from there is between the
  /// user and the app they picked; this app does not know and does not send
  /// anything itself.
  shared,

  /// The share sheet was not available, so the text is on the clipboard
  /// instead. The user is told exactly that, including what to do with it.
  copied,

  /// The user closed the share sheet without choosing anything.
  dismissed,

  /// Neither worked.
  failed,
}

class Handover {
  const Handover(this.outcome, this.message);

  final HandoverOutcome outcome;

  /// What to tell the user. Never claims the file was sent: the app has no way
  /// to send anything.
  final String message;
}

/// Hands one text file to the user's own apps.
///
/// The app never sends, uploads or posts anything. It puts a file in front of
/// the user and they choose what happens next - mail, chat, cloud drive, or
/// nothing. When the platform has no share sheet for files, which is the usual
/// case in a desktop browser, the text goes to the clipboard and the message
/// says so rather than letting a half-finished share read as a sent file.
Future<Handover> handOver({
  required String text,
  required String fileName,
  required String mimeType,
  required String subject,
  required String clipboardAdvice,
}) async {
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile.fromData(
            Uint8List.fromList(utf8.encode(text)),
            mimeType: mimeType,
            name: fileName,
          ),
        ],
        fileNameOverrides: <String>[fileName],
        subject: subject,
      ),
    );
    switch (result.status) {
      case ShareResultStatus.success:
        return Handover(
          HandoverOutcome.shared,
          'Handed $fileName to the app you chose. This app does not send '
          'anything itself, so check it arrived.',
        );
      case ShareResultStatus.dismissed:
        return const Handover(
          HandoverOutcome.dismissed,
          'Nothing was shared. The entry is still in the register.',
        );
      case ShareResultStatus.unavailable:
        return _toClipboard(text, fileName, clipboardAdvice);
    }
  } on Exception {
    return _toClipboard(text, fileName, clipboardAdvice);
  }
}

Future<Handover> _toClipboard(
  String text,
  String fileName,
  String advice,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return Handover(
      HandoverOutcome.copied,
      'This device has no way to share a file, so $fileName is on the '
      'clipboard instead. $advice',
    );
  } on Exception catch (e) {
    return Handover(
      HandoverOutcome.failed,
      'The file could not be shared or copied on this device ($e). Nothing '
      'has left the app.',
    );
  }
}
