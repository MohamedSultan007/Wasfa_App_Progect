// Display translations never change a stored prescription or its identity key.
import '../core/ai/prescription_models.dart';

const _terms = <(String, String)>[
  ('غير مقروء', 'Not readable'),
  ('غير محدد', 'Not specified'),
  ('قبل الأكل', 'Before food'),
  ('بعد الأكل', 'After food'),
  ('مع الأكل', 'With food'),
  ('مع أو بدون أكل', 'With or without food'),
  ('مرة يومياً', 'Once daily'),
  ('مرتين يومياً', 'Twice daily'),
  ('3 مرات يومياً', '3 times daily'),
  ('قبل النوم', 'Before bed'),
  ('صباحاً', 'In the morning'),
  ('مساءً', 'In the evening'),
  ('قرص واحد', 'One tablet'),
  ('دليل الدواء المصري', 'Egyptian Drug Database'),
  ('موثّق من openFDA', 'Verified by openFDA'),
  ('قاعدة محلية', 'Local database'),
  ('دواء تجريبي', 'Sample medicine'),
  ('مثال توضيحي', 'Illustrative example'),
  ('مثال توضيحي للجرعة', 'Example dose'),
  ('مثال توضيحي للمواعيد', 'Example schedule'),
  ('مثال توضيحي للمدة', 'Example duration'),
  ('ده مثال للعرض بس، مش تعليمات لاستخدام دواء حقيقي.',
      'This is a demo only, not instructions for a real medicine.'),
  ('ثقة عالية', 'High confidence'),
  ('ثقة متوسطة', 'Medium confidence'),
  ('ثقة منخفضة', 'Low confidence'),
  ('تم تناولها', 'Taken'),
  ('جاية', 'Upcoming'),
  ('متأخرة', 'Overdue'),
  ('تحتاج مراجعة', 'Review needed'),
];

String _key(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('٣', '3')
    .replaceAll(RegExp(r'\s+'), ' ');

final _byText = <String, (String, String)>{
  for (final term in _terms) _key(term.$1): term,
  for (final term in _terms) _key(term.$2): term,
  for (final alias in ['Unreadable', 'غير واضح', 'مش واضح'])
    _key(alias): _terms[0],
  for (final alias in ['Unknown', 'Unspecified', 'غير معروف', 'غير معروفة', 'غير محددة'])
    _key(alias): _terms[1],
  _key('ثلاث مرات يوميا'): ('3 مرات يومياً', '3 times daily'),
  'high': ('ثقة عالية', 'High confidence'),
  'medium': ('ثقة متوسطة', 'Medium confidence'),
  'low': ('ثقة منخفضة', 'Low confidence'),
};

final _arabicLetter = RegExp(r'[\u0621-\u063A\u0641-\u064A\u066E-\u06D3]');
final _latinLetter = RegExp(r'[A-Za-z]');

bool isTextInDisplayLanguage(String value, bool isEnglish) => isEnglish
    ? !_arabicLetter.hasMatch(value)
    : _arabicLetter.hasMatch(value) || !_latinLetter.hasMatch(value);

String localizeMedicineFieldValue(String value, bool isEnglish,
    {bool keepName = false, String? fallback}) {
  final clean = value.trim();
  final term = _byText[_key(clean)];
  if (term != null) return isEnglish ? term.$2 : term.$1;
  // Names and compounds identify the exact prescribed product in either script.
  if (keepName || isTextInDisplayLanguage(clean, isEnglish)) return clean;
  return fallback ?? (isEnglish ? 'Check the original prescription' : 'راجع الروشتة الأصلية');
}

String localizedExplanation(PrescriptionMedicine medicine, bool isEnglish,
    {required String fallback}) {
  final purpose = localizeMedicineFieldValue(
    medicine.purposeFor(isEnglish ? 'en' : 'ar'), isEnglish, fallback: '',
  );
  final instruction = localizeMedicineFieldValue(
    medicine.simpleArabicInstruction, isEnglish, fallback: '',
  );
  final parts = {if (purpose.isNotEmpty) purpose, if (instruction.isNotEmpty) instruction};
  return parts.isEmpty ? fallback : parts.join(' ');
}

String localizedDisplayName(String? saved, bool isEnglish, {bool isGuest = true}) {
  if (saved == null || saved.trim().isEmpty ||
      (isGuest && ['ضيف', 'guest'].contains(_key(saved)))) {
    return isEnglish ? 'Guest' : 'ضيف';
  }
  return saved;
}
