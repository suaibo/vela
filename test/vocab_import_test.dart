import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vocab_import.dart';

void main() {
  test('blank gloss and word-internal punctuation survive entry from the vocabulary sheet', () {
    expect(parseVocabularyLine('sustain'), (word: 'sustain', meaning: ''));
    expect(parseVocabularyLine(' long-term '), (word: 'long-term', meaning: ''));
    expect(parseVocabularyLine('follow-up - 后续：跟进'), (word: 'follow-up', meaning: '后续：跟进'));
    expect(parseVocabularyLine('well-being-幸福'), (word: 'well-being', meaning: '幸福'));
    expect(parseVocabularyLine("can't wait\t迫不及待"), (word: "can't wait", meaning: '迫不及待'));
  });
}
