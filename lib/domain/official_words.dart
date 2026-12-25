/// The words that the Estonian language institute (EKI) lists up to level B1.
/// Rada's own deck says nothing about B1, so words are counted against these.
class OfficialWords {
  final Set<String> _a2, _b1; // B1 without the words up to A2
  const OfficialWords(this._a2, this._b1);

  /// Read together with the starter deck when Rada opens.
  static OfficialWords list = const OfficialWords({}, {});

  int get upToA2 => _a2.length;
  int get upToB1 => _a2.length + _b1.length;

  bool contains(String word) {
    final w = word.trim();
    return _has(w) || _has(w.toLowerCase());
  }

  bool isA2(String word) {
    final w = word.trim();
    return _a2.contains(w) || _a2.contains(w.toLowerCase());
  }

  bool _has(String w) => _a2.contains(w) || _b1.contains(w);

  /// "= A1" opens a level, then one word per line.
  factory OfficialWords.parse(String raw) {
    final a2 = <String>{}, b1 = <String>{};
    var into = a2;
    for (final line in raw.split('\n')) {
      final w = line.trim();
      if (w.isEmpty || w.startsWith('#')) continue;
      if (w.startsWith('= ')) {
        into = w == '= B1' ? b1 : a2;
      } else {
        into.add(w);
      }
    }
    return OfficialWords(a2, b1);
  }
}
