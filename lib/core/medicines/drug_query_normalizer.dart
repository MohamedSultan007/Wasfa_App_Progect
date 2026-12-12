class DrugQueryNormalizer {
  static const _brands = {
    'كونجستال': 'congestal',
    'كونجيستال': 'congestal',
    'بانتوبرازول': 'pantoprazole',
    'بوليفريش': 'polyfresh',
    'اكرتين': 'acretin',
    'اكراتين': 'acretin',
    'اكريتين': 'acretin',
    'اكاراتين': 'acretin',
    'اكرتن': 'acretin',
    'acretine': 'acretin',
    'بيبانثين': 'bepanthen',
    'بيبانتين': 'bepanthen',
    'بيبانثن': 'bepanthen',
    'بانثينول': 'panthenol',
    'بانتينول': 'panthenol',
    'ماكرو بانثينول': 'macro panthenol',
    'ماكرو بانتينول': 'macro panthenol',
    'اكني فري': 'acne free',
    'بولى فريش': 'polyfresh',
    'بولي فريش': 'polyfresh',
    'poly fresh': 'polyfresh',
  };

  static const _ingredients = {
    'تريتين': 'tretinoin',
    'تريتينوين': 'tretinoin',
    'tretin': 'tretinoin',
    'تريتن': 'tretinoin',
    'ايزوتريتينوين': 'isotretinoin',
    'ديكسبانثين': 'dexpanthenol',
    'ديكسبانثينول': 'dexpanthenol',
    'ديكسابانثينول': 'dexpanthenol',
    'دكسبانثينول': 'dexpanthenol',
    'dexapanthenol': 'dexpanthenol',
    'dex panthenol': 'dexpanthenol',
    'd panthenol': 'dexpanthenol',
    'panthenol': 'dexpanthenol',
    'بانثينول': 'dexpanthenol',
    'بانتينول': 'dexpanthenol',
  };

  static String productName(String value) {
    final normalized = normalize(value);
    final aliases = _brands.keys.where(
      (alias) => normalized == alias || normalized.startsWith('$alias '),
    );
    final alias = aliases.fold(
      '',
      (longest, alias) => alias.length > longest.length ? alias : longest,
    );
    if (alias.isNotEmpty) {
      return '${_brands[alias]}${normalized.substring(alias.length)}';
    }
    if (normalized.length < 5 ||
        !RegExp(r'^[\u0621-\u064A]+$').hasMatch(normalized)) {
      return normalized;
    }
    final completions = _brands.entries
        .where((entry) => entry.key.startsWith(normalized))
        .map((entry) => entry.value)
        .toSet();
    return completions.length == 1 ? completions.single : normalized;
  }

  static String ingredientKey(String value) =>
      (value
              .replaceAll(
                RegExp(
                  r'paracetamol\s*\(acetaminophen\)',
                  caseSensitive: false,
                ),
                'paracetamol',
              )
              .split(
                RegExp(r'\s*(?:[+/،;]|\band\b|\sو\s)\s*', caseSensitive: false),
              )
              .map(normalize)
              .where((item) => item.isNotEmpty)
              .map((item) => _ingredients[item] ?? item)
              .toSet()
              .toList()
            ..sort())
          .join('+');
  static String normalize(String value) {
    var text = value
        .toLowerCase()
        .replaceAllMapped(
          RegExp(
            r'[\d٠-٩]+(?:[.,٫]\d+)?\s*(?:mg|mcg|µg|gm|g|ml|iu|مجم|ملجم|جم|جرام|مل|وحدة)?',
            caseSensitive: false,
          ),
          (_) => ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(?:tab|tabs|tablet|tablets|cap|caps|capsule|capsules|syrup|cream|ointment|amp|ampoule|sr|xr|forte|oral|susp|suspension)\b',
            caseSensitive: false,
          ),
          ' ',
        );
    text = text
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670ـ]'), '')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF+ ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text;
  }

  static List<String> activeIngredients(String value) {
    final normalized = normalize(value);
    if (normalized.isEmpty) return const [];
    final compound = normalized.toLowerCase().split(
      RegExp(r'\s*(?:/|\+|and|و)\s*'),
    );
    final ingredients = compound
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    if (ingredients.isEmpty) return const [];

    String canonical(String ingredient) {
      final lower = ingredient.toLowerCase().trim();
      if (lower.contains('amoxicillin') || lower.contains('amoxycillin')) {
        return 'amoxicillin';
      }
      if (lower.contains('clavulan')) return 'clavulanic acid';
      if (lower.contains('famotidine')) return 'famotidine';
      if (lower.contains('bisoprolol')) return 'bisoprolol';
      if (lower.contains('metformin')) return 'metformin';
      if (lower.contains('paracetamol') || lower.contains('acetaminophen')) {
        return 'paracetamol';
      }
      return lower;
    }

    final result = ingredients.map(canonical).toSet().toList(growable: false);
    if (result.length > 1 && result.contains('amoxicillin')) {
      return ['amoxicillin'];
    }
    return result;
  }

  static String primaryIngredient(String value) {
    final parts = activeIngredients(value);
    return parts.isEmpty ? normalize(value) : parts.first;
  }
}
