// ignore_for_file: implementation_imports
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:homr_flutter/src/inference/encoded_symbol.dart';
import 'package:homr_flutter/src/pipeline/musicxml_assembler.dart';

EncodedSymbol _sym(String rhythm, [String position = '.']) => EncodedSymbol(
    rhythm: rhythm, pitch: '.', lift: '.', articulation: '.', position: position);

EncodedSymbol _q(String pitch, String position) => EncodedSymbol(
    rhythm: 'note_4', pitch: pitch, lift: '_', articulation: '_', position: position);

/// One line of two joined treble staves, as the transformer reads it:
/// `clef chord clef keySignature [timeSignature]`, then one bar of two
/// quarters on each staff.
List<EncodedSymbol> _line(String upper, String lower, {bool time = false}) => [
      _sym('clef_G2', 'upper'), _sym('chord'), _sym('clef_G2', 'lower'),
      _sym('keySignature_0'),
      if (time) _sym('timeSignature/4'),
      _q(upper, 'upper'), _sym('chord'), _q(lower, 'lower'),
      _q(upper, 'upper'), _sym('chord'), _q(lower, 'lower'),
      _sym('barline'),
      _sym('newline'),
    ];

void main() {
  test('a second line of joined staves starts with its notes, not a rest', () {
    // The second line's clefs and key repeat the first's and are dropped;
    // the `chord` between the clefs used to stay and glue the first note to
    // the `newline`, which came out as a whole-bar rest.
    final xml = MusicXmlAssembler.assemble([
      [..._line('C5', 'C4', time: true), ..._line('E5', 'A3')],
    ]);
    final doc = XmlDocument.parse(xml);
    expect(doc.findAllElements('rest'), isEmpty);
    final notes = [
      for (final n in doc.findAllElements('note'))
        '${n.findAllElements('step').first.innerText}'
            '${n.findAllElements('octave').first.innerText}'
            '/${n.findElements('staff').first.innerText}',
    ];
    expect(notes, [
      'C5/1', 'C4/2', 'C5/1', 'C4/2', //
      'E5/1', 'A3/2', 'E5/1', 'A3/2',
    ]);
    expect(doc.findAllElements('measure'), hasLength(2));
  });
}
