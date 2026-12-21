// Hebrew to English for search words the dictionary doesn't know.
//
// Order: the dictionary on the phone (hebrew.dart), then translations kept on
// the phone, then a small server of ours that asks an AI model (Cloudflare
// Workers AI) when there is internet. Only the search words are sent, with a
// random id for this install so the server can limit how many translations
// one phone uses a day. Photos never leave the phone. Without internet, or
// when the server's daily share is used up, search goes on with the
// dictionary alone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'native.dart';

/// Thrown when a word isn't known on the phone and the server can't be asked.
class NotOnPhone implements Exception {
  const NotOnPhone();
}

class CloudTranslate {
  CloudTranslate._();

  /// The translation server (photosearch-translate on Cloudflare Workers).
  /// Empty turns it off (offline only). It holds no key: the server itself
  /// is allowed to use the AI model.
  static const endpoint = String.fromEnvironment(
    'TRANSLATE_URL',
    defaultValue: 'https://photosearch-translate.gilmilberg1.workers.dev/translate',
  );

  static const _cacheKey = 'translate.cache.v1';
  static const _deviceKey = 'translate.device.v1';
  static const _maxKept = 3000;
  static const _timeout = Duration(milliseconds: 2500);

  /// Hebrew (lower case, trimmed) to English, most recent last.
  static final _cache = <String, String>{};
  static Future<void>? _loading;
  static String? _device;

  /// Translations the server failed on lately, so a search without internet
  /// doesn't wait for the timeout on every keystroke.
  static DateTime? _offlineUntil;

  /// The same normalizing as the server's normalizeQuery: no niqqud,
  /// punctuation as spaces, one space between words, lower case.
  static String _key(String text) => text
      .replaceAll(RegExp(r'[\u0591-\u05C7]'), '')
      .replaceAll(RegExp('[\u05F3\u05F4\'"`.,!?;:()\\[\\]{}<>]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  static Future<void> _load() => _loading ??= () async {
        try {
          final raw = await Native.getPref(_cacheKey);
          if (raw != null && raw.isNotEmpty) {
            final m = jsonDecode(raw);
            if (m is Map) {
              for (final e in m.entries) {
                if (e.key is String && e.value is String) _cache[e.key as String] = e.value as String;
              }
            }
          }
          _device = await Native.getPref(_deviceKey);
          if (_device == null || _device!.length < 16) {
            final r = Random.secure();
            _device = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
            await Native.setPref(_deviceKey, _device!);
          }
        } catch (_) {}
      }();

  static Timer? _saveLater;
  static void _keep(String key, String english) {
    _cache.remove(key);
    _cache[key] = english;
    while (_cache.length > _maxKept) {
      _cache.remove(_cache.keys.first);
    }
    _saveLater?.cancel();
    _saveLater = Timer(const Duration(seconds: 2), () {
      unawaited(Native.setPref(_cacheKey, jsonEncode(_cache)).catchError((_) {}));
    });
  }

  /// A translation kept on the phone, or throws [NotOnPhone].
  static Future<String> onPhone(String text) async {
    await _load();
    final hit = _cache[_key(text)];
    if (hit != null && hit.isNotEmpty) return hit;
    throw const NotOnPhone();
  }

  /// Kept on the phone, else asks the server. Throws [NotOnPhone] when the
  /// server can't answer (no internet, daily share used up, turned off).
  static Future<String> translate(String text) async {
    try {
      return await onPhone(text);
    } on NotOnPhone {
      // ask the server below
    }
    final key = _key(text);
    if (endpoint.isEmpty || key.isEmpty || key.length > 80) throw const NotOnPhone();
    final until = _offlineUntil;
    if (until != null && DateTime.now().isBefore(until)) throw const NotOnPhone();
    final english = await _ask(key);
    if (english == null || english.isEmpty) throw const NotOnPhone();
    _keep(key, english);
    return english;
  }

  static final _inFlight = <String, Future<String?>>{};

  static Future<String?> _ask(String key) => _inFlight[key] ??= () async {
        final client = HttpClient()..connectionTimeout = _timeout;
        try {
          final req = await client.postUrl(Uri.parse(endpoint)).timeout(_timeout);
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode({'q': key, 'device_id': _device ?? ''})));
          final res = await req.close().timeout(_timeout);
          final body = await res.transform(utf8.decoder).join().timeout(_timeout);
          if (res.statusCode == 429) {
            // This phone's or everyone's share for today is used up; the
            // server counts days in UTC.
            final now = DateTime.now().toUtc();
            _offlineUntil = DateTime.utc(now.year, now.month, now.day + 1).toLocal();
            return null;
          }
          if (res.statusCode != 200) return null;
          final m = jsonDecode(body);
          final en = m is Map ? m['en'] : null;
          if (en is! String) return null;
          final clean = en.trim();
          // Only plain English comes back into a search.
          if (clean.isEmpty || clean.length > 120 || RegExp(r'[\u0590-\u05ff]').hasMatch(clean)) return null;
          _offlineUntil = null;
          return clean;
        } catch (_) {
          _offlineUntil = DateTime.now().add(const Duration(seconds: 45));
          return null;
        } finally {
          client.close(force: true);
          unawaited(Future<void>.delayed(Duration.zero, () => _inFlight.remove(key)));
        }
      }();
}
