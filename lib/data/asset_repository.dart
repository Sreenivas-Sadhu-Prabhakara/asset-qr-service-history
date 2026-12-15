import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/register.dart';

/// Reads and writes the whole register to this device's own storage.
///
/// One JSON document under one key: every asset and every service entry ever
/// written on this device. There is no server, no sync and no account, and
/// nothing in this class opens a socket.
///
/// Where that document actually sits, which the README repeats because it is
/// the answer to "who can read this":
///
/// * Android - the app's private `shared_prefs` XML, under the app's own user
///   id in `/data/data/dev.openmsme.assetqr/`.
/// * iOS - `NSUserDefaults` inside the app's own container.
/// * Web - `localStorage` for the origin the app is served from, inside the
///   browser profile of whoever is signed in to that computer.
class AssetRepository {
  AssetRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a device that would not hand over any storage. The app still runs;
  /// it cannot keep anything, and the home screen says so rather than letting
  /// a technician believe a visit was saved.
  AssetRepository.unavailable() : _prefs = null;

  /// Versioned, so a future format change can migrate rather than guess.
  static const String storageKey = 'assetqr.register.v1';

  final SharedPreferences? _prefs;

  /// Whether this device gave the app somewhere to keep the register.
  bool get isPersistent => _prefs != null;

  /// Opens the stored register.
  ///
  /// A missing or empty document is an empty register. A document that will
  /// not parse is **not** quietly treated as empty: [loadProblem] is set and
  /// the app refuses to write over the top of it, because overwriting a
  /// register that failed to parse would destroy the record it holds.
  Register load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      _loadProblem = null;
      return Register.empty;
    }
    try {
      final parsed = Register.fromJson(jsonDecode(raw) as Object?);
      _loadProblem = null;
      return parsed;
    } on FormatException catch (e) {
      _loadProblem =
          'The stored register would not parse (${e.message}). Nothing has '
          'been changed. Take a copy of the app data before writing anything '
          'else.';
      return Register.empty;
    }
  }

  String? _loadProblem;

  /// Set when [load] found a document it could not read. Shown on the home
  /// screen, and it blocks writing.
  String? get loadProblem => _loadProblem;

  /// Writes the register. Returns false if the platform refused to store it,
  /// which the caller must surface rather than swallow.
  Future<bool> save(Register register) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    try {
      return await prefs.setString(storageKey, jsonEncode(register.toJson()));
    } on Exception {
      return false;
    }
  }

  /// Forgets everything on this device. Used by "delete all data" in settings,
  /// which asks twice first.
  Future<bool> clear() async {
    _loadProblem = null;
    return await _prefs?.remove(storageKey) ?? true;
  }
}
