import '../../app/medicine_display.dart';
import '../ai/prescription_models.dart';

class SpeechScriptBuilder {
  const SpeechScriptBuilder._();

  static String build(
    PrescriptionMedicine medicine, {
    required String languageCode,
    required String unknownPurpose,
  }) {
    final isArabic = languageCode == 'ar';
    final name = localizeMedicineFieldValue(medicine.brandName, !isArabic, keepName: true);
    final purpose = _firstSentence(localizeMedicineFieldValue(medicine.purposeFor(languageCode), !isArabic, fallback: ''));
    final dose = localizeMedicineFieldValue(medicine.dosage, !isArabic);
    final firstSentence = purpose.isEmpty
        ? name
        : '$name: ${_limit(purpose, 150)}';
    final secondSentence =
        dose.isEmpty || dose == unclearValue || dose == 'Not readable'
        ? (isArabic
              ? 'راجع الجرعة مع الصيدلي'
              : 'Check the dose with a pharmacist')
        : '${isArabic ? 'الجرعة' : 'Dose'}: ${_limit(dose, 56)}';
    final intro = _limit(
      purpose.isEmpty
          ? '$name: ${_firstSentence(unknownPurpose)}'
          : firstSentence,
      168,
    );
    return _limit('$intro. $secondSentence.', 240);
  }

  static String _limit(String text, int maxLength) {
    final runes = text.runes;
    if (runes.length <= maxLength) return text;
    return '${String.fromCharCodes(runes.take(maxLength - 1)).trimRight()}…';
  }

  static String _firstSentence(String text) {
    final clean = text.trim();
    final end = RegExp(r'[.!؟。]').firstMatch(clean)?.start ?? clean.length;
    return clean.substring(0, end).trim();
  }
}

String medicineVoiceText(
  PrescriptionMedicine medicine, {
  required String languageCode,
  required String unknownPurpose,
}) {
  return SpeechScriptBuilder.build(
    medicine,
    languageCode: languageCode,
    unknownPurpose: unknownPurpose,
  );
}
