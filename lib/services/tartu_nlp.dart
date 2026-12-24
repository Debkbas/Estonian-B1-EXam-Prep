import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/corrections.dart';
import '../domain/grammar.dart';

/// The University of Tartu's open language services: no key, no account. The
/// text goes to Tartu, which the screens say.
class TartuNlp {
  final http.Client Function() _client;
  const TartuNlp([this._client = http.Client.new]);

  static const _root = 'https://api.tartunlp.ai';

  /// Translations fetched since the app started.
  static final Map<String, String> _known = {};

  Future<Map<String, dynamic>> _post(
      String path, Map<String, Object?> body) async {
    final client = _client();
    try {
      final r = await client
          .post(Uri.parse('$_root/$path'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 40));
      if (r.statusCode != 200) {
        throw Exception('api.tartunlp.ai HTTP ${r.statusCode}');
      }
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  /// Corrected sentences; empty when nothing was found.
  Future<List<Correction>> grammar(String text) async {
    final r = await _post('grammar', {'language': 'et', 'text': text});
    return correctionsFrom(
        text, parseFixes(text, r['corrections'] as List? ?? const []));
  }

  /// Estonian to English.
  Future<String> translate(String text) async {
    final known = _known[text];
    if (known != null) return known;
    final r = await _post('translation/v2',
        {'text': text, 'src': 'est', 'tgt': 'eng', 'domain': 'general'});
    return _known[text] = (r['result'] as String).trim();
  }
}
