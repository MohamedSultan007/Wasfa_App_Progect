import 'dart:convert';

import 'package:flutter/services.dart';

import '../ai/prescription_models.dart';
import 'drug_knowledge_service.dart';

enum DrugAlertSeverity { medium, high }

enum DrugAlertType { duplicateIngredient, drugInteraction, safetyNote }

class DrugSafetyAlert {
  const DrugSafetyAlert({
    required this.id,
    required this.type,
    required this.severity,
    required this.medicineA,
    required this.medicineB,
    required this.titleAr,
    required this.titleEn,
    required this.explanationAr,
    required this.explanationEn,
    required this.adviceAr,
    required this.adviceEn,
    this.source,
    this.medicineBEn = '',
  });

  final String id;
  final DrugAlertType type;
  final DrugAlertSeverity severity;
  final String medicineA;
  final String medicineB;
  final String medicineBEn;
  final String titleAr;
  final String titleEn;
  final String explanationAr;
  final String explanationEn;
  final String adviceAr;
  final String adviceEn;
  final String? source;

  String titleFor(String languageCode) =>
      languageCode == 'ar' ? titleAr : titleEn;

  String explanationFor(String languageCode) =>
      languageCode == 'ar' ? explanationAr : explanationEn;

  String adviceFor(String languageCode) =>
      languageCode == 'ar' ? adviceAr : adviceEn;

  String medicineBFor(String languageCode) => languageCode == 'ar'
      ? medicineB
      : medicineBEn.isEmpty
      ? medicineB
      : medicineBEn;
}

class DrugInteractionRule {
  const DrugInteractionRule({
    required this.id,
    required this.ingredientA,
    required this.ingredientB,
    required this.severity,
    required this.titleAr,
    required this.titleEn,
    required this.explanationAr,
    required this.explanationEn,
    required this.adviceAr,
    required this.adviceEn,
    required this.source,
    this.contextual = false,
  });

  final String id;
  final Set<String> ingredientA;
  final Set<String> ingredientB;
  final DrugAlertSeverity severity;
  final String titleAr;
  final String titleEn;
  final String explanationAr;
  final String explanationEn;
  final String adviceAr;
  final String adviceEn;
  final String source;
  final bool contextual;

  factory DrugInteractionRule.fromJson(Object? source) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Expected an interaction rule object.');
    }

    String stringField(String key) {
      final value = source[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Interaction rule is missing "$key".');
      }
      return value.trim();
    }

    Set<String> stringSet(String key) {
      final value = source[key];
      if (value is! List ||
          value.isEmpty ||
          value.any((item) => item is! String || item.trim().isEmpty)) {
        throw FormatException('Interaction rule field "$key" is invalid.');
      }
      return Set.unmodifiable(value.cast<String>().map((item) => item.trim()));
    }

    final severity = switch (source['severity']) {
      'medium' => DrugAlertSeverity.medium,
      'high' => DrugAlertSeverity.high,
      _ => throw const FormatException('Interaction severity is invalid.'),
    };
    final contextual = source['contextual'];
    if (contextual != null && contextual is! bool) {
      throw const FormatException('Interaction context flag is invalid.');
    }

    return DrugInteractionRule(
      id: stringField('id'),
      ingredientA: stringSet('ingredientA'),
      ingredientB: stringSet('ingredientB'),
      severity: severity,
      titleAr: stringField('titleAr'),
      titleEn: stringField('titleEn'),
      explanationAr: stringField('explanationAr'),
      explanationEn: stringField('explanationEn'),
      adviceAr: stringField('adviceAr'),
      adviceEn: stringField('adviceEn'),
      source: stringField('source'),
      contextual: contextual == true,
    );
  }
}

class DrugInteractionService {
  DrugInteractionService({
    required this.knowledge,
    required List<DrugInteractionRule> rules,
  }) : _rules = List.unmodifiable(rules);

  static const assetPath = 'assets/data/drug_interactions.json';

  final DrugKnowledgeService knowledge;
  final List<DrugInteractionRule> _rules;

  List<DrugInteractionRule> get rules => _rules;

  static Future<DrugInteractionService> fromAsset({
    required DrugKnowledgeService knowledge,
    AssetBundle? bundle,
  }) async {
    final source = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['interactions'] is! List) {
      throw const FormatException('The local interaction database is invalid.');
    }
    return DrugInteractionService(
      knowledge: knowledge,
      rules: (decoded['interactions'] as List)
          .map(DrugInteractionRule.fromJson)
          .toList(growable: false),
    );
  }

  static bool fdaTextMentionsIngredient(String text, String ingredient) {
    final clean = ingredient.trim();
    if (clean.isEmpty) return false;
    final escaped = RegExp.escape(clean);
    return RegExp(
      r'(?<![a-z0-9])' + escaped + r'(?![a-z0-9])',
      caseSensitive: false,
    ).hasMatch(text);
  }

  List<DrugSafetyAlert> analyzeOpenFdaInteractions({
    required List<PrescriptionMedicine> medicines,
    Map<String, String> fdaInteractionsByBrand = const {},
  }) {
    final alerts = <DrugSafetyAlert>[];
    for (final medicine in medicines) {
      final text =
          fdaInteractionsByBrand[medicine.brandName] ?? medicine.interactions;
      if (text.isEmpty) continue;
      for (final other in medicines) {
        if (identical(medicine, other) ||
            medicine.persistenceKey == other.persistenceKey) {
          continue;
        }
        final ingredients = {
          ...knowledge.ingredientIdsFor(other),
          ...CanonicalIngredientResolver.resolve(other.brandName),
          ...CanonicalIngredientResolver.resolve(other.activeIngredientGuess),
        };
        if (!ingredients.any(
          (ingredient) =>
              fdaTextMentionsIngredient(text, ingredient.replaceAll('_', ' ')),
        )) {
          continue;
        }
        final names = [medicine.brandName, other.brandName]
          ..sort(
            (left, right) =>
                normalizeMedicineName(left)
                    .compareTo(normalizeMedicineName(right)),
          );
        alerts.add(
          DrugSafetyAlert(
            id: 'openfda:${names.map(normalizeMedicineName).join(':')}',
            type: DrugAlertType.drugInteraction,
            severity: DrugAlertSeverity.high,
            medicineA: medicine.brandName,
            medicineB: other.brandName,
            titleAr: 'تداخل دوائي موثّق من openFDA',
            titleEn: 'openFDA documented drug interaction',
            explanationAr: 'جاء ذكر المادة الفعالة صراحةً في نص التداخلات الرسمي. يُنصح بالحذر وعدم جمع الدواءين دون مراجعة.',
            explanationEn: 'The active ingredient is explicitly mentioned in the official interaction text. Caution is advised before combining them.',
            adviceAr: _arabicSafetyClosing,
            adviceEn: _englishSafetyClosing,
            source: 'openFDA Drug Labeling API',
          ),
        );
      }
    }
    return List.unmodifiable(alerts);
  }

  List<DrugSafetyAlert> analyze({
    required List<PrescriptionMedicine> medicines,
    List<PrescriptionMedicine> previouslySaved = const [],
  }) {
    final savedCount = previouslySaved.length;
    final all = [...previouslySaved, ...medicines];
    final alertIds = <String>{};
    final alerts = <DrugSafetyAlert>[];

    void addAlert(DrugSafetyAlert alert) {
      if (alertIds.add(alert.id)) alerts.add(alert);
    }

    final ingredientSets = all
        .map(knowledge.ingredientIdsFor)
        .toList(growable: false);

    for (var left = 0; left < all.length; left++) {
      for (var right = left + 1; right < all.length; right++) {
        if (left >= savedCount && right >= savedCount) {
          // Both medicines are newly reviewed and are still compared below.
        } else if (right < savedCount) {
          continue;
        }

        final leftMedicine = all[left];
        final rightMedicine = all[right];
        if (leftMedicine.persistenceKey == rightMedicine.persistenceKey) {
          continue;
        }
        final sharedIngredients = ingredientSets[left].intersection(
          ingredientSets[right],
        );
        if (sharedIngredients.isNotEmpty) {
          final names = [leftMedicine.brandName, rightMedicine.brandName]
            ..sort(
              (a, b) =>
                  normalizeMedicineName(a).compareTo(normalizeMedicineName(b)),
            );
          addAlert(
            DrugSafetyAlert(
              id: 'duplicate:${names.map(normalizeMedicineName).join(':')}',
              type: DrugAlertType.duplicateIngredient,
              severity: DrugAlertSeverity.high,
              medicineA: names[0],
              medicineB: names[1],
              titleAr: 'تكرار المادة الفعالة',
              titleEn: 'Duplicate active ingredient',
              explanationAr:
                  'قد يحتوي ${names[0]} و${names[1]} على نفس المادة الفعالة (${sharedIngredients.join('، ')}). جمعهما قد يكرر الجرعة دون قصد.',
              explanationEn:
                  '${names[0]} and ${names[1]} may contain the same active ingredient (${sharedIngredients.join(', ')}), which could unintentionally duplicate the dose.',
              adviceAr: _arabicSafetyClosing,
              adviceEn: _englishSafetyClosing,
            ),
          );
        }

        for (final rule in _rules.where((rule) => !rule.contextual)) {
          final directMatch =
              ingredientSets[left].any(rule.ingredientA.contains) &&
              ingredientSets[right].any(rule.ingredientB.contains);
          final reverseMatch =
              ingredientSets[right].any(rule.ingredientA.contains) &&
              ingredientSets[left].any(rule.ingredientB.contains);
          if (!directMatch && !reverseMatch) continue;

          final names = [leftMedicine.brandName, rightMedicine.brandName];
          final normalizedNames = names.map(normalizeMedicineName).toList()
            ..sort();
          addAlert(
            DrugSafetyAlert(
              id: 'interaction:${rule.id}:$normalizedNames',
              type: DrugAlertType.drugInteraction,
              severity: rule.severity,
              medicineA: names[0],
              medicineB: names[1],
              titleAr: rule.titleAr,
              titleEn: rule.titleEn,
              explanationAr: rule.explanationAr,
              explanationEn: rule.explanationEn,
              adviceAr: '${rule.adviceAr} $_arabicSafetyClosing',
              adviceEn: '${rule.adviceEn} $_englishSafetyClosing',
              source: rule.source,
            ),
          );
        }
      }
    }

    for (
      var medicineIndex = 0;
      medicineIndex < medicines.length;
      medicineIndex++
    ) {
      final allIndex = savedCount + medicineIndex;
      for (final rule in _rules.where((rule) => rule.contextual)) {
        if (!ingredientSets[allIndex].any(rule.ingredientA.contains)) continue;
        final contextualName = rule.ingredientB.contains('alcohol')
            ? 'الكحول عند تناوله'
            : 'فحوصات الصبغة';
        final contextualNameEn = rule.ingredientB.contains('alcohol')
            ? 'alcohol, if consumed'
            : 'contrast imaging';
        addAlert(
          DrugSafetyAlert(
            id: 'context:${rule.id}:${allIndex.toString()}',
            type: DrugAlertType.safetyNote,
            severity: rule.severity,
            medicineA: medicines[medicineIndex].brandName,
            medicineB: contextualName,
            medicineBEn: contextualNameEn,
            titleAr: rule.titleAr,
            titleEn: rule.titleEn,
            explanationAr: rule.explanationAr,
            explanationEn: rule.explanationEn,
            adviceAr: '${rule.adviceAr} $_arabicSafetyClosing',
            adviceEn: '${rule.adviceEn} $_englishSafetyClosing',
            source: rule.source,
          ),
        );
      }
    }

    for (final alert in analyzeOpenFdaInteractions(medicines: all)) {
      addAlert(alert);
    }

    return List.unmodifiable(alerts);
  }
}

const _arabicSafetyClosing =
    'لا توقّف الدواء من نفسك، واسأل الدكتور أو الصيدلي فوراً.';
const _englishSafetyClosing =
    'Do not stop a medicine on your own; ask your doctor or pharmacist promptly.';
