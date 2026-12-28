/// Checks the public GitHub Releases endpoint. No credentials are used.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart';

const repository = 'zenou101/FishMate';

class Release {
  const Release(this.version, this.notes, this.apkUrl, this.pageUrl);
  final String version;
  final String notes;

  /// Null unless the expected, correctly named asset is attached.
  final String? apkUrl;
  final String pageUrl;
}

/// Compares dotted version numbers. Build metadata after `+` is ignored.
bool isNewer(String candidate, String installed) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp('^v'), '')
      .split(RegExp(r'[+-]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final a = parts(candidate), b = parts(installed);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Returns null when the project has published no release.
Future<Release?> latestRelease([http.Client? client]) async {
  final http.Response r;
  try {
    r = await (client ?? http.Client())
        .get(
          Uri.https('api.github.com', '/repos/$repository/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Gullwind'},
        )
        .timeout(const Duration(seconds: 15));
  } catch (_) {
    throw ApiException('Could not reach GitHub. Check your internet connection.');
  }
  if (r.statusCode == 404) return null;
  if (r.statusCode != 200) throw ApiException('GitHub could not be checked (error ${r.statusCode}).');
  final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final version = (j['tag_name'] as String).replaceFirst(RegExp('^v'), '');
  final expected = 'Gullwind-$version.apk';
  String? apk;
  for (final asset in (j['assets'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    final url = asset['browser_download_url'] as String? ?? '';
    if (asset['name'] == expected && url.startsWith('https://github.com/$repository/releases/download/')) apk = url;
  }
  return Release(version, j['body'] as String? ?? '', apk, 'https://github.com/$repository/releases');
}
