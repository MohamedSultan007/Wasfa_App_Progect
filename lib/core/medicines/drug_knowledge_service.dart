import 'dart:convert';

import 'package:flutter/services.dart';

import '../ai/prescription_models.dart';

class DrugKnowledgeEntry {
  const DrugKnowledgeEntry({
    required this.brandEn,
    required this.brandAr,
    required this.aliases,
    required this.ingredients,
    required this.categoryAr,
    required this.categoryEn,
    required this.purposeAr,
    required this.purposeEn,
    required this.foodAdviceAr,
    required this.foodAdviceEn,
  });

  final String brandEn;
  final String brandAr;
  final List<String> aliases;
  final List<String> ingredients;
  final String categoryAr;
  final String categoryEn;
  final String purposeAr;
  final String purposeEn;
  final String foodAdviceAr;
  final String foodAdviceEn;

  factory DrugKnowledgeEntry.fromJson(Object? source) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Expected a medicine knowledge object.');
    }

    String stringField(String key) {
      final value = source[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Medicine knowledge is missing "$key".');
      }
      return value.trim();
    }

    List<String> stringList(String key) {
      final value = source[key];
      if (value is! List ||
          value.isEmpty ||
          value.any((item) => item is! String || item.trim().isEmpty)) {
        throw FormatException('Medicine knowledge field "$key" is invalid.');
      }
      return List.unmodifiable(value.cast<String>().map((item) => item.trim()));
    }

    return DrugKnowledgeEntry(
      brandEn: stringField('brandEn'),
      brandAr: stringField('brandAr'),
      aliases: stringList('aliases'),
      ingredients: stringList('ingredients'),
      categoryAr: stringField('categoryAr'),
      categoryEn: stringField('categoryEn'),
      purposeAr: stringField('purposeAr'),
      purposeEn: stringField('purposeEn'),
      foodAdviceAr: stringField('foodAdviceAr'),
      foodAdviceEn: stringField('foodAdviceEn'),
    );
  }
}

class DrugKnowledgeService {
  DrugKnowledgeService({required List<DrugKnowledgeEntry> entries})
    : _entries = List.unmodifiable(entries);

  static const assetPath = 'assets/data/egypt_medicines_db.json';

  final List<DrugKnowledgeEntry> _entries;

  List<DrugKnowledgeEntry> get entries => _entries;

  static Future<DrugKnowledgeService> fromAsset({AssetBundle? bundle}) async {
    final source = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['medicines'] is! List) {
      throw const FormatException('The local medicine database is invalid.');
    }
    return DrugKnowledgeService(
      entries: (decoded['medicines'] as List)
          .map(DrugKnowledgeEntry.fromJson)
          .toList(growable: false),
    );
  }

  DrugKnowledgeEntry? lookup(String? name) {
    final normalized = normalizeMedicineName(name ?? '');
    if (normalized.isEmpty) return null;
    for (final entry in _entries) {
      if (entry.aliases.any(
        (alias) => normalizeMedicineName(alias) == normalized,
      )) {
        return entry;
      }
    }

    final ingredientId = ingredientIdForName(name ?? '');
    if (ingredientId == null) return null;
    for (final entry in _entries) {
      if (entry.ingredients.contains(ingredientId)) return entry;
    }
    return null;
  }

  Set<String> ingredientIdsFor(PrescriptionMedicine medicine) {
    final brandMatch = _entryForBrand(medicine.brandName);
    final ids = <String>{...?brandMatch?.ingredients};
    ids.addAll(_ingredientIdsFromText(medicine.brandName));
    ids.addAll(_ingredientIdsFromText(medicine.activeIngredientGuess));
    return Set.unmodifiable(ids);
  }

  PrescriptionReading enrichReading(PrescriptionReading reading) {
    return PrescriptionReading(
      medicines: List.unmodifiable(reading.medicines.map(enrichMedicine)),
      readabilityWarnings: reading.readabilityWarnings,
    );
  }

  PrescriptionMedicine enrichMedicine(PrescriptionMedicine medicine) {
    final knowledge =
        _entryForBrand(medicine.brandName) ??
        lookup(medicine.activeIngredientGuess);
    final canonicalIngredients = ingredientIdsFor(medicine);
    final ingredient = _isUnknownIngredient(medicine.activeIngredientGuess)
        ? (knowledge?.ingredients ?? canonicalIngredients.toList()).join(' + ')
        : medicine.activeIngredientGuess;
    if (knowledge == null) {
      return ingredient == medicine.activeIngredientGuess
          ? medicine
          : medicine.copyWith(activeIngredientGuess: ingredient);
    }
    final nonOral = medicine.hasNonOralClue;
    if (medicine.purposeAr.trim().isNotEmpty &&
        medicine.purposeEn.trim().isNotEmpty &&
        (nonOral ||
            (medicine.foodAdviceAr.trim().isNotEmpty &&
                medicine.foodAdviceEn.trim().isNotEmpty)) &&
        ingredient == medicine.activeIngredientGuess) {
      return medicine;
    }
    return medicine.copyWith(
      activeIngredientGuess: ingredient,
      purposeAr: medicine.purposeAr.trim().isEmpty
          ? knowledge.purposeAr
          : medicine.purposeAr,
      purposeEn: medicine.purposeEn.trim().isEmpty
          ? knowledge.purposeEn
          : medicine.purposeEn,
      foodAdviceAr: !nonOral && medicine.foodAdviceAr.trim().isEmpty
          ? knowledge.foodAdviceAr
          : medicine.foodAdviceAr,
      foodAdviceEn: !nonOral && medicine.foodAdviceEn.trim().isEmpty
          ? knowledge.foodAdviceEn
          : medicine.foodAdviceEn,
    );
  }

  DrugKnowledgeEntry? _entryForBrand(String brandName) {
    final normalized = normalizeMedicineName(brandName);
    if (normalized.isEmpty) return null;
    for (final entry in _entries) {
      if (entry.aliases.any(
        (alias) => normalizeMedicineName(alias) == normalized,
      )) {
        return entry;
      }
    }
    return null;
  }

  Set<String> _ingredientIdsFromText(String text) {
    final normalized = normalizeIngredientText(text);
    if (normalized.isEmpty) return const {};
    final matches = CanonicalIngredientResolver.resolve(text).toSet();
    for (final entry in _entries) {
      for (final ingredient in entry.ingredients) {
        final normalizedIngredient = normalizeIngredientText(
          ingredient.replaceAll('_', ' '),
        );
        if (CanonicalIngredientResolver.containsPhrase(
          normalized,
          normalizedIngredient,
        )) {
          matches.add(ingredient);
        }
      }
    }
    for (final entry in _entries) {
      for (final alias in entry.aliases) {
        if (normalizeIngredientText(alias) == normalized) {
          matches.addAll(entry.ingredients);
        }
      }
    }
    return matches;
  }

  String? ingredientIdForName(String name) {
    final ids = _ingredientIdsFromText(name);
    if (ids.length == 1) return ids.single;
    return null;
  }
}

String normalizeMedicineName(String value) {
  return normalizeIngredientText(value).replaceAll(' ', '');
}

bool _isUnknownIngredient(String value) {
  final normalized = normalizeIngredientText(value);
  return normalized.isEmpty ||
      normalized == normalizeIngredientText('غير مقروء') ||
      normalized == normalizeIngredientText('Unreadable');
}

String normalizeIngredientText(String value) {
  var normalized = value
      .toLowerCase()
      .replaceAll('ـ', '')
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('_', ' ')
      .replaceAll(
        RegExp(
          r'[\d٠-٩]+(?:[.,٫]\d+)?\s*(?:mg|mcg|µg|g|gm|ml|iu|مجم|ملجم|جم|جرام|مل|وحدة)?',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  normalized = normalized
      .split(' ')
      .map(
        (word) =>
            word.startsWith('ال') && word.length > 3 ? word.substring(2) : word,
      )
      .join(' ');
  return normalized;
}

class CanonicalIngredientResolver {
  const CanonicalIngredientResolver._();

  static const Set<String> _nsaidIngredients = {
    'diclofenac',
    'ibuprofen',
    'ketoprofen',
    'naproxen',
    'meloxicam',
    'celecoxib',
    'indomethacin',
    'mefenamic_acid',
    'etoricoxib',
    'piroxicam',
    'ketorolac',
    'etodolac',
    'aceclofenac',
    'lornoxicam',
    'nabumetone',
    'nimesulide',
  };
  static const List<String> _nsaidAliases = [
    'nsaid',
    'nsaids',
    'nonsteroidal anti inflammatory drug',
    'nonsteroidal anti inflammatory drugs',
    'مضاد التهاب غير ستيرويدي',
    'مضادات الالتهاب غير الستيرويدية',
  ];

  static const Map<String, List<String>> _aliases = {
    'warfarin': [
      'warfarin',
      'warfarin sodium',
      'marevan',
      'marivan',
      'ماريفان',
      'وارفارين',
      'ورفارين',
    ],
    'aspirin': [
      'aspirin',
      'acetylsalicylic acid',
      'acetylsalicylate',
      'asa',
      'aspocid',
      'jusprin',
      'rivo',
      'اسبرين',
      'أسبرين',
      'اسبوسيد',
      'جوسبرين',
      'ريفو',
    ],
    'ibuprofen': [
      'ibuprofen',
      'brufen',
      'marcofen',
      'بروفين',
      'ايبوبروفين',
      'إيبوبروفين',
      'ماركوفين',
    ],
    'diclofenac': [
      'diclofenac',
      'cataflam',
      'voltaren',
      'declophen',
      'كتافلام',
      'فولتارين',
      'ديكلوفيناك',
    ],
    'ketoprofen': ['ketoprofen', 'profenid', 'كيتوبروفين'],
    'naproxen': ['naproxen', 'naprosyn', 'نابروكسين'],
    'meloxicam': ['meloxicam', 'mobic', 'ميلوكسيكام'],
    'celecoxib': ['celecoxib', 'celebrex', 'سيليكوكسيب'],
    'indomethacin': ['indomethacin', 'indocid', 'اندوميثاسين'],
    'mefenamic_acid': [
      'mefenamic acid',
      'mefenamic_acid',
      'ponstan',
      'بونستان',
    ],
    'etoricoxib': ['etoricoxib', 'arcoxia', 'ايتوريكوكسيب'],
    'piroxicam': ['piroxicam', 'feldene', 'بيروكسيكام'],
    'ketorolac': ['ketorolac', 'toradol', 'كيتورولاك'],
    'etodolac': ['etodolac', 'lodine', 'ايتودولاك'],
    'aceclofenac': ['aceclofenac', 'airtal', 'اسيكلوفيناك'],
    'lornoxicam': ['lornoxicam', 'xefo', 'لورنوكسيكام'],
    'nabumetone': ['nabumetone', 'relafen', 'نابوميتون'],
    'nimesulide': ['nimesulide', 'nimulid', 'نيميسوليد'],
    'clopidogrel': [
      'clopidogrel',
      'plavix',
      'بلافكس',
      'كلوبيدوجريل',
      'كلوبيدوغريل',
    ],
    'omeprazole': ['omeprazole', 'gasec', 'losec', 'اوميبرازول'],
    'esomeprazole': ['esomeprazole', 'nexium', 'نيكسيوم', 'ازوميبرازول'],
    'pantoprazole': ['pantoprazole', 'controloc', 'كونترولوك', 'بانتوبرازول'],
    'amoxicillin': [
      'amoxicillin',
      'amoxycillin',
      'amoxil',
      'amoxicillin clavulanate',
      'amoxicillin clavulanic acid',
      'augmentin',
      'hibiotic',
      'curam',
      'هيبيوتك',
      'اوجمنتين',
      'كيورام',
    ],
    'clavulanate': [
      'clavulanate',
      'clavulanic acid',
      'amoxicillin clavulanate',
      'amoxicillin clavulanic acid',
      'augmentin',
      'hibiotic',
      'curam',
      'هيبيوتك',
      'اوجمنتين',
      'كيورام',
    ],
    'paracetamol': [
      'paracetamol',
      'acetaminophen',
      'panadol',
      'abimol',
      'paramol',
      'بنادول',
      'ابيمول',
      'باراسيتامول',
    ],
    'bisoprolol': ['bisoprolol', 'concor', 'كونكور'],
    'metformin': [
      'metformin',
      'cidophage',
      'glucophage',
      'سيدوفاج',
      'جلوكوفاج',
    ],
    'salbutamol': ['salbutamol', 'albuterol', 'ventolin', 'فنتولين'],
    'atenolol': ['atenolol', 'tenormin', 'اتينولول'],
    'perindopril': ['perindopril', 'coversyl', 'كوفيرسيل'],
    'lisinopril': ['lisinopril', 'zestril', 'ليسينوبريل'],
    'valsartan': ['valsartan', 'diovan', 'ديوفان'],
    'verapamil': ['verapamil', 'isoptin', 'فيراباميل'],
    'diltiazem': ['diltiazem', 'tildiem', 'ديلتيازيم'],
    'spironolactone': ['spironolactone', 'aldactone', 'الداكتون'],
    'simvastatin': ['simvastatin', 'zocor', 'سيمفاستاتين'],
    'clarithromycin': ['clarithromycin', 'klacid', 'كلاسيد'],
    'metronidazole': ['metronidazole', 'flagyl', 'فلاجيل', 'ميترونيدازول'],
    'atorvastatin': ['atorvastatin', 'lipitor', 'اتورفاستاتين'],
    'domperidone': ['domperidone', 'motilium', 'موتيليوم'],
    'prednisolone': ['prednisolone', 'deltacortril', 'بريدنيزولون'],
    'ciprofloxacin': ['ciprofloxacin', 'cipro', 'سيبروفلوكساسين', 'سيبرو'],
    'calcium': ['calcium', 'كالسيوم'],
    'ferrous_sulfate': [
      'ferrous sulfate',
      'iron sulfate',
      'ferrous_sulfate',
      'حديد',
    ],
    'levothyroxine': ['levothyroxine', 'euthyrox', 'ليفوثيروكسين', 'ثيروكسين'],
    'furosemide': ['furosemide', 'lasix', 'فوروسيميد', 'لازيكس'],
    'rivaroxaban': ['rivaroxaban', 'xarelto', 'ريفاروكسابان'],
    'apixaban': ['apixaban', 'eliquis', 'ابيكسابان'],
    'famotidine': ['famotidine', 'pepcid', 'فاموتيدين'],
    'gliclazide': ['gliclazide', 'diamicron', 'جليكلازيد'],
    'glimepiride': ['glimepiride', 'amaryl', 'جليميبرايد'],
    'insulin_glargine': [
      'insulin glargine',
      'insulin_glargine',
      'lantus',
      'انسولين جلارجين',
    ],
    'iodinated_contrast': [
      'iodinated contrast',
      'iodinated_contrast',
      'contrast dye',
      'صبغة يودية',
    ],
    'alcohol': ['alcohol', 'ethanol', 'كحول'],
  };

  static final Map<String, Set<String>> _aliasIndex = _buildAliasIndex();

  static Map<String, Set<String>> _buildAliasIndex() {
    final aliases = <String, Set<String>>{};
    for (final entry in _aliases.entries) {
      for (final alias in entry.value) {
        aliases
            .putIfAbsent(normalizeIngredientText(alias), () => <String>{})
            .add(entry.key);
      }
    }
    return Map.unmodifiable({
      for (final entry in aliases.entries)
        entry.key: Set<String>.unmodifiable(entry.value),
    });
  }

  static Set<String> resolve(String text) {
    final normalized = normalizeIngredientText(text);
    if (normalized.isEmpty) return const {};
    final matches = <String>{};
    if (_nsaidAliases.any(
      (alias) => containsPhrase(normalized, normalizeIngredientText(alias)),
    )) {
      matches.addAll(_nsaidIngredients);
    }
    for (final entry in _aliasIndex.entries) {
      if (containsPhrase(normalized, entry.key)) matches.addAll(entry.value);
    }
    return Set.unmodifiable(matches);
  }

  static bool containsPhrase(String text, String phrase) {
    if (text.isEmpty || phrase.isEmpty) return false;
    return ' $text '.contains(' $phrase ');
  }
}
