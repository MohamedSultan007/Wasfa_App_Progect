final _rtl = RegExp(r'[\u0590-\u08ff\ufb1d-\ufefc]');
final _ltr = RegExp(r'[A-Za-z\u00c0-\u02af]');

/// Keeps an embedded name from reordering the words and punctuation around it.
String isolateName(String name, {required bool isArabic}) {
  final oppositeDirection = isArabic ? _ltr : _rtl;
  return oppositeDirection.hasMatch(name) ? '\u2068$name\u2069' : name;
}
