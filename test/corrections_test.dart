import 'package:flutter_test/flutter_test.dart';
import 'package:rada/domain/corrections.dart';

void main() {
  test('a tick behind the last sentence is no part of it', () {
    final r = splitTutorReply('Võtke kolm korda päevas. --- ✓');
    expect((r.reply, r.notes), ('Võtke kolm korda päevas.', '✓'));
  });

  test('reads the shapes tutors actually write', () {
    expect(
      parseCorrections('''
Here are your corrections:
- Ma lähen kool → Ma lähen kooli (illative case)
2. "mina tahab" -> "mina tahan" (first person)
* **kaks lapsed** → **kaks last** – partitive after numbers
ma elan Tallinn => ma elan Tallinnas
'''),
      const [
        Correction('Ma lähen kool', 'Ma lähen kooli', 'illative case'),
        Correction('mina tahab', 'mina tahan', 'first person'),
        Correction('kaks lapsed', 'kaks last', 'partitive after numbers'),
        Correction('ma elan Tallinn', 'ma elan Tallinnas', ''),
      ],
    );
  });

  test('ignores praise, unchanged and unclear lines', () {
    expect(
        parseCorrections('✓\nWell done!\nTere → Tere\na → b → c\n → x'), isEmpty);
  });

  test('keeps hyphenated Estonian words whole', () {
    expect(parseCorrections('võibolla → võib-olla (hyphen)'),
        const [Correction('võibolla', 'võib-olla', 'hyphen')]);
  });

  test('splits a chat reply from its notes', () {
    final r = splitTutorReply('Tere! Kuidas läheb?\n---\nx → y (z)');
    expect(r.reply, 'Tere! Kuidas läheb?');
    expect(r.notes, 'x → y (z)');
    expect(splitTutorReply('Tore!\n--- ✓').notes, '✓');
    expect(splitTutorReply('Tore!').notes, '');
  });

  test('writing feedback: only the CORRECTIONS section', () {
    const feedback = 'SCORE: 15/25\nSTRENGTHS: clear → good\n'
        '**CORRECTIONS:**\n- ma lähen kool → ma lähen kooli (case)\n'
        'IMPROVED VERSION:\nTere → tsau';
    expect(parseCorrections(correctionsSection(feedback)),
        const [Correction('ma lähen kool', 'ma lähen kooli', 'case')]);
    expect(correctionsSection('SCORE: 25/25'), '');
  });
}
