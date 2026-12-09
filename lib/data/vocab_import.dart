/// A line can contain just an English term or a term and an optional gloss.
({String word, String meaning}) parseVocabularyLine(String line) {
  final separator = RegExp(r'\s+-\s*|-\s+|-(?=[\u3400-\u9fff])|[\t—:：|]').firstMatch(line);
  if (separator == null) return (word: line.trim(), meaning: '');
  return (
    word: line.substring(0, separator.start).trim(),
    meaning: line.substring(separator.end).trim(),
  );
}
