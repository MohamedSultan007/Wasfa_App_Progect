import 'dart:convert';

import '../medicines/dosage_form.dart';
import '../medicines/drug_query_normalizer.dart';

const unclearValue = 'غير مقروء';
const unreadableValueEn = 'Unreadable';

const allowedMealTimings = [
  'قبل الأكل',
  'بعد الأكل',
  'مع الأكل',
  'مع أو بدون أكل',
  'غير محدد',
];
const allowedMealTimingsEn = [
  'Before food',
  'After food',
  'With food',
  'With or without food',
  'Not specified',
];

class PrescriptionMedicine {
  const PrescriptionMedicine({
    required this.brandName,
    required this.activeIngredientGuess,
    required this.dosage,
    required this.frequency,
    required this.mealTiming,
    required this.duration,
    required this.simpleArabicInstruction,
    required this.confidence,
    required this.uncertainFields,
    this.englishTradeName = '',
    this.activeIngredientEn = '',
    this.dosageFormHint = '',
    this.purposeAr = '',
    this.purposeEn = '',
    this.foodAdviceAr = '',
    this.foodAdviceEn = '',
    this.price,
    this.interactions = '',
  });

  final String brandName;
  final String activeIngredientGuess;
  final String dosage;
  final String frequency;
  final String mealTiming;
  final String duration;
  final String simpleArabicInstruction;
  final String confidence;
  final List<String> uncertainFields;
  final String englishTradeName;
  final String activeIngredientEn;
  final String dosageFormHint;
  final String purposeAr;
  final String purposeEn;
  final String foodAdviceAr;
  final String foodAdviceEn;
  final double? price;
  final String interactions;

  String purposeFor(String languageCode) =>
      languageCode == 'ar' ? purposeAr : purposeEn;

  List<String> get formClues => [
    dosage,
    frequency,
    simpleArabicInstruction,
    dosageFormHint,
    if (groundingBrand != brandName) brandName,
  ];

  String get groundingBrand {
    final catalogued = DrugQueryNormalizer.productName(brandName);
    return englishTradeName.trim().isEmpty ||
            catalogued != DrugQueryNormalizer.normalize(brandName)
        ? brandName
        : englishTradeName;
  }

  String get groundingIngredient => activeIngredientEn.trim().isEmpty
      ? activeIngredientGuess
      : activeIngredientEn;

  DosageForm? get dosageForm =>
      DosageForm.forPrescription(brandName, formClues);

  bool get hasNonOralClue => DosageForm.hasNonOralClue(brandName, formClues);

  String foodAdviceFor(String languageCode) {
    final advice = languageCode == 'ar' ? foodAdviceAr : foodAdviceEn;
    if (advice.isEmpty) return advice;
    if (hasNonOralClue) return '';
    return advice;
  }

  String get persistenceKey => [
    brandName,
    activeIngredientGuess,
    dosage,
    frequency,
    duration,
  ].map((value) => value.trim().toLowerCase()).join('|');

  Map<String, Object?> toJson() => {
    'brandName': brandName,
    'activeIngredientGuess': activeIngredientGuess,
    'dosage': dosage,
    'frequency': frequency,
    'mealTiming': mealTiming,
    'duration': duration,
    'simpleArabicInstruction': simpleArabicInstruction,
    'confidence': confidence,
    'uncertainFields': uncertainFields,
    if (englishTradeName.isNotEmpty) 'englishTradeName': englishTradeName,
    if (activeIngredientEn.isNotEmpty) 'activeIngredientEn': activeIngredientEn,
    if (dosageFormHint.isNotEmpty) 'dosageForm': dosageFormHint,
    'purposeAr': purposeAr,
    'purposeEn': purposeEn,
    'foodAdviceAr': foodAdviceAr,
    'foodAdviceEn': foodAdviceEn,
    'price': price,
    'interactions': interactions,
  };

  factory PrescriptionMedicine.fromJson(Object? source) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Expected a saved medicine object.');
    }

    String requiredString(String key) {
      final value = source[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Saved medicine is missing "$key".');
      }
      return value.trim();
    }

    String optionalString(String key) {
      final value = source[key];
      if (value == null) return '';
      if (value is! String) {
        throw FormatException('Saved medicine field "$key" is invalid.');
      }
      return value.trim();
    }

    double? optionalPrice() {
      final value = source['price'];
      if (value == null) return null;
      if (value is num) return value.toDouble();
      if (value is String) {
        final parsed = double.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw const FormatException('Saved medicine price is invalid.');
    }

    final rawUncertainFields = source['uncertainFields'];
    if (rawUncertainFields is! List ||
        rawUncertainFields.any((field) => field is! String)) {
      throw const FormatException(
        'Saved medicine uncertainty data is invalid.',
      );
    }
    final confidence = requiredString('confidence');
    if (!const {'high', 'medium', 'low'}.contains(confidence)) {
      throw const FormatException('Saved medicine confidence is invalid.');
    }

    return PrescriptionMedicine(
      brandName: requiredString('brandName'),
      activeIngredientGuess: optionalString('activeIngredientGuess'),
      dosage: requiredString('dosage'),
      frequency: requiredString('frequency'),
      mealTiming: requiredString('mealTiming'),
      duration: requiredString('duration'),
      simpleArabicInstruction: requiredString('simpleArabicInstruction'),
      confidence: confidence,
      uncertainFields: List.unmodifiable(rawUncertainFields.cast<String>()),
      englishTradeName: optionalString('englishTradeName'),
      activeIngredientEn: optionalString('activeIngredientEn'),
      dosageFormHint: optionalString('dosageForm'),
      purposeAr: optionalString('purposeAr'),
      purposeEn: optionalString('purposeEn'),
      foodAdviceAr: optionalString('foodAdviceAr'),
      foodAdviceEn: optionalString('foodAdviceEn'),
      price: optionalPrice(),
      interactions: optionalString('interactions'),
    );
  }

  PrescriptionMedicine copyWith({
    String? brandName,
    String? activeIngredientGuess,
    String? dosage,
    String? frequency,
    String? mealTiming,
    String? duration,
    String? simpleArabicInstruction,
    String? confidence,
    List<String>? uncertainFields,
    String? englishTradeName,
    String? activeIngredientEn,
    String? dosageFormHint,
    String? purposeAr,
    String? purposeEn,
    String? foodAdviceAr,
    String? foodAdviceEn,
    double? price,
    String? interactions,
  }) {
    return PrescriptionMedicine(
      brandName: brandName ?? this.brandName,
      activeIngredientGuess:
          activeIngredientGuess ?? this.activeIngredientGuess,
      dosage: dosage ?? this.dosage,
      frequency: frequency ?? this.frequency,
      mealTiming: mealTiming ?? this.mealTiming,
      duration: duration ?? this.duration,
      simpleArabicInstruction:
          simpleArabicInstruction ?? this.simpleArabicInstruction,
      confidence: confidence ?? this.confidence,
      uncertainFields: uncertainFields ?? this.uncertainFields,
      englishTradeName: englishTradeName ?? this.englishTradeName,
      activeIngredientEn: activeIngredientEn ?? this.activeIngredientEn,
      dosageFormHint: dosageFormHint ?? this.dosageFormHint,
      purposeAr: purposeAr ?? this.purposeAr,
      purposeEn: purposeEn ?? this.purposeEn,
      foodAdviceAr: foodAdviceAr ?? this.foodAdviceAr,
      foodAdviceEn: foodAdviceEn ?? this.foodAdviceEn,
      price: price ?? this.price,
      interactions: interactions ?? this.interactions,
    );
  }

  bool needsReviewFor(String field) {
    return confidence != 'high' || uncertainFields.contains(field);
  }
}

class PrescriptionReading {
  const PrescriptionReading({
    required this.medicines,
    required this.readabilityWarnings,
  });

  final List<PrescriptionMedicine> medicines;
  final List<String> readabilityWarnings;

  factory PrescriptionReading.fromJson(
    String source, {
    String unreadableValue = unclearValue,
  }) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }

    final rawMedicines = decoded['medicines'];
    if (rawMedicines is! List) {
      throw const FormatException('Expected a medicines list.');
    }

    final medicines = rawMedicines
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Expected a medicine object.');
          }
          return _medicineFromJson(item, unreadableValue);
        })
        .toList(growable: false);

    final warnings = decoded['readabilityWarnings'];
    if (warnings != null && warnings is! List) {
      throw const FormatException('Expected readabilityWarnings to be a list.');
    }

    return PrescriptionReading(
      medicines: medicines,
      readabilityWarnings: warnings == null
          ? const []
          : warnings.whereType<String>().toList(growable: false),
    );
  }

  static PrescriptionMedicine _medicineFromJson(
    Map<String, dynamic> json,
    String unreadableValue,
  ) {
    final uncertainFields = <String>[
      if (json['uncertainFields'] is List)
        ...(json['uncertainFields'] as List).whereType<String>(),
    ];

    String fieldValue(String key) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) {
        final candidate = value.trim();
        if (candidate == 'مش واضح — راجعه مع الصيدلي' ||
            candidate == 'مش واضح' ||
            candidate == 'Unclear — check with a pharmacist') {
          if (!uncertainFields.contains(key)) uncertainFields.add(key);
          return unreadableValue;
        }
        return candidate;
      }
      if (!uncertainFields.contains(key)) uncertainFields.add(key);
      return unreadableValue;
    }

    final rawConfidence = json['confidence'];
    final confidence = switch (rawConfidence) {
      'high' || 'medium' || 'low' => rawConfidence as String,
      _ => 'low',
    };
    final brandName = fieldValue('brandName');
    final dosage = fieldValue('dosage');
    final frequency = fieldValue('frequency');
    var instruction = fieldValue('simpleArabicInstruction');
    var mealTiming = fieldValue('mealTiming');
    String metadata(String key) =>
        json[key] is String ? (json[key] as String).trim() : '';
    final dosageFormHint = metadata('dosageForm');
    if (DosageForm.hasNonOralClue(brandName, [
      dosage,
      frequency,
      instruction,
      dosageFormHint,
    ])) {
      final written = _mealTimingIndex(json['mealTimingEvidence']);
      final isArabic = unreadableValue != unreadableValueEn;
      final timings = isArabic ? allowedMealTimings : allowedMealTimingsEn;
      mealTiming = written == null ? timings.last : timings[written];
      if (written == null && _mealTimingIndex(instruction) != null) {
        instruction = [dosage, frequency].join(' · ');
      }
    }
    return PrescriptionMedicine(
      brandName: brandName,
      activeIngredientGuess: fieldValue('activeIngredientGuess'),
      dosage: dosage,
      frequency: frequency,
      duration: fieldValue('duration'),
      simpleArabicInstruction: instruction,
      mealTiming: mealTiming,
      confidence: confidence,
      uncertainFields: List.unmodifiable(uncertainFields),
      englishTradeName: metadata('englishTradeName'),
      activeIngredientEn: metadata('activeIngredientEn'),
      dosageFormHint: dosageFormHint,
      purposeAr: json['purposeAr'] is String
          ? (json['purposeAr'] as String).trim()
          : '',
      purposeEn: json['purposeEn'] is String
          ? (json['purposeEn'] as String).trim()
          : '',
    );
  }

  static int? _mealTimingIndex(Object? value) {
    if (value is! String) return null;
    final text = value.toLowerCase().replaceAll('أ', 'ا');
    if (RegExp(r'قبل (?:ال)?(?:اكل|طعام)|before (?:food|meals?|eating)')
        .hasMatch(text)) {
      return 0;
    }
    if (RegExp(r'بعد (?:ال)?(?:اكل|طعام)|after (?:food|meals?|eating)')
        .hasMatch(text)) {
      return 1;
    }
    if (RegExp(r'مع (?:ال)?(?:اكل|طعام)|with (?:food|meals?)').hasMatch(text)) {
      return 2;
    }
    return null;
  }
}

PrescriptionReading demoPrescription({String languageCode = 'ar'}) {
  if (languageCode != 'ar') {
    return const PrescriptionReading(
      medicines: [
        PrescriptionMedicine(
          brandName: 'Sample medicine',
          activeIngredientGuess: 'Illustrative example',
          dosage: 'Example dose',
          frequency: 'Example schedule',
          mealTiming: 'Not specified',
          duration: 'Example duration',
          simpleArabicInstruction:
              'This is a demo only, not instructions for a real medicine.',
          confidence: 'high',
          uncertainFields: [],
        ),
      ],
      readabilityWarnings: [],
    );
  }
  return const PrescriptionReading(
    medicines: [
      PrescriptionMedicine(
        brandName: 'دواء تجريبي',
        activeIngredientGuess: 'مثال توضيحي',
        dosage: 'مثال توضيحي للجرعة',
        frequency: 'مثال توضيحي للمواعيد',
        mealTiming: 'غير محدد',
        duration: 'مثال توضيحي للمدة',
        simpleArabicInstruction:
            'ده مثال للعرض بس، مش تعليمات لاستخدام دواء حقيقي.',
        confidence: 'high',
        uncertainFields: [],
      ),
    ],
    readabilityWarnings: [],
  );
}
