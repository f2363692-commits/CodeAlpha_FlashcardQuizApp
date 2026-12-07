import 'text_preprocessor.dart';

/// Algorithm 3: Bilingual Tokenizer (AR / EN / Technical Identifiers).
///
/// Preserves technical identifiers (`FSRS-5`, `UTF-8`, `1NF`) and provides
/// optional Arabic + English stopword filtering strictly for analytical
/// algorithms (TF-IDF, RAKE, TextRank) — never for altering source `rawText`.
class BilingualTokenizer {
  const BilingualTokenizer({this.preprocessor = const TextPreprocessor()});

  final TextPreprocessor preprocessor;

  static const Set<String> englishStopwords = {
    'a', 'an', 'the', 'and', 'or', 'but', 'if', 'then', 'else', 'when',
    'at', 'by', 'for', 'with', 'about', 'against', 'between', 'into',
    'through', 'during', 'before', 'after', 'above', 'below', 'to', 'from',
    'up', 'down', 'in', 'out', 'on', 'off', 'over', 'under', 'again',
    'further', 'once', 'here', 'there', 'all', 'any', 'both', 'each',
    'few', 'more', 'most', 'other', 'some', 'such', 'no', 'nor', 'not',
    'only', 'own', 'same', 'so', 'than', 'too', 'very', 'can', 'will',
    'just', 'should', 'now', 'is', 'are', 'was', 'were', 'be', 'been',
    'being', 'have', 'has', 'had', 'do', 'does', 'did', 'of', 'that',
    'this', 'these', 'those', 'it', 'its', 'as', 'which', 'who', 'whom',
  };

  /// Normalized Arabic stopwords (matching [TextPreprocessor.normalizeForSearch] output).
  static const Set<String> arabicStopwords = {
    'في', 'من', 'الي', 'علي', 'عن', 'مع', 'او', 'و', 'ان', 'انها', 'انه',
    'هذا', 'هذه', 'ذلك', 'تلك', 'التي', 'الذي', 'الذين', 'اللواتي', 'هو',
    'هي', 'هم', 'هن', 'ما', 'لا', 'لم', 'لن', 'قد', 'كان', 'كانت', 'يكون',
    'تكون', 'كل', 'بين', 'عند', 'حتي', 'بعد', 'قبل', 'ثم', 'كما', 'بينما',
    'حيث', 'اذا', 'اذ', 'بل', 'لكن', 'ايضا', 'فقط', 'بشكل', 'خلال', 'عبر',
    'ضمن', 'دون', 'بدون', 'نحو', 'لدي', 'له', 'لها', 'بها', 'به', 'فيها',
    'فيه', 'منها', 'منه', 'عليها', 'عليه', 'اليها', 'اليه',
  };

  List<String> tokenize(
    String input, {
    bool removeStopwords = false,
    int minLength = 1,
  }) {
    final norm = preprocessor.normalizeForSearch(input);
    if (norm.isEmpty) return const [];
    final tokens = <String>[];
    for (final raw in norm.split(' ')) {
      final token = raw.replaceAll(RegExp(r'^-+|-+$'), '');
      if (token.length < minLength) continue;
      if (removeStopwords && isStopword(token)) continue;
      tokens.add(token);
    }
    return tokens;
  }

  bool isStopword(String normalizedToken) {
    return englishStopwords.contains(normalizedToken) ||
        arabicStopwords.contains(normalizedToken);
  }
}
