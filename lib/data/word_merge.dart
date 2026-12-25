import 'package:drift/drift.dart' show Value;

import 'db.dart';
import 'seed_loader.dart' show seedTimestamp;

DateTime _later(DateTime? a, DateTime? b) {
  final x = a ?? seedTimestamp, y = b ?? seedTimestamp;
  return x.isAfter(y) ? x : y;
}

/// Whether part a replaces part b. Times are whole seconds; within the same
/// one, [a] and [b] decide, so that every device picks the same side.
bool _wins(DateTime? aAt, DateTime? bAt, String a, String b) {
  final x = aAt ?? seedTimestamp, y = bAt ?? seedTimestamp;
  return x.isAfter(y) || (x.isAtSameMomentAs(y) && a.compareTo(b) > 0);
}

extension WordParts on VocabItem {
  /// Whoever knows the two dates keeps updatedAt at the later one. If it is
  /// not, a Rada up to 0.10.1 wrote the row: all of it counts as changed then.
  VocabItem get dated =>
      !updatedAt.isAfter(seedTimestamp) ||
              _later(editedAt, fsrsUpdatedAt).isAtSameMomentAs(updatedAt)
          ? this
          : copyWith(
              editedAt: Value(updatedAt), fsrsUpdatedAt: Value(updatedAt));

  String get _text =>
      [deleted, et, en, exampleEt, exampleEn, source, chapterId, prompt]
          .join('\n');

  String get _review => [
        fsrsLastReview?.millisecondsSinceEpoch,
        fsrsState,
        fsrsStep,
        fsrsStability,
        fsrsDifficulty,
        fsrsDue?.millisecondsSinceEpoch,
      ].join('\n');
}

/// What [into] becomes once it has seen [from], or null if that changes
/// nothing. The text (with its removal) and the review state each come from
/// the side that changed them last.
VocabItem? mergeWord(VocabItem from, VocabItem into) {
  final a = from.dated, b = into.dated;
  final text = _wins(a.editedAt, b.editedAt, a._text, b._text);
  final review =
      _wins(a.fsrsUpdatedAt, b.fsrsUpdatedAt, a._review, b._review);
  if (!text && !review) return null;
  final r = review ? a : b;
  return (text ? a : b).copyWith(
    fsrsDue: Value(r.fsrsDue),
    fsrsStability: r.fsrsStability,
    fsrsDifficulty: r.fsrsDifficulty,
    fsrsState: r.fsrsState,
    fsrsStep: Value(r.fsrsStep),
    fsrsLastReview: Value(r.fsrsLastReview),
    fsrsUpdatedAt: Value(r.fsrsUpdatedAt),
    updatedAt: _later(a.updatedAt, b.updatedAt),
    deviceId: from.deviceId,
  );
}
