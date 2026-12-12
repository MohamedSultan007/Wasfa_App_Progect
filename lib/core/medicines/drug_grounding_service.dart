import 'dart:convert';

import 'package:flutter/services.dart';

import '../storage/local_key_value_store.dart';
import 'dosage_form.dart';
import 'egyptian_drug_service.dart';
import 'openfda_service.dart';
import 'drug_query_normalizer.dart';

class GroundedDrugInfo {
  const GroundedDrugInfo({
    required this.brandName,
    required this.activeIngredient,
    required this.arabicName,
    required this.company,
    required this.price,
    required this.uses,
    required this.indications,
    required this.interactions,
    required this.warnings,
    required this.sources,
    required this.purposeAr,
    required this.purposeEn,
    this.formDescription = '',
  });
  final String brandName;
  final String arabicName;
  final String activeIngredient;
  final String company;
  final double? price;
  final String uses;
  final String indications;
  final String interactions;
  final String warnings;
  final List<String> sources;
  final String purposeAr;
  final String purposeEn;
  final String formDescription;
}

class DrugDetails {
  const DrugDetails(this.info, this.alternatives);
  final GroundedDrugInfo info;
  final List<EgyptianDrug> alternatives;
}

class DrugGroundingService {
  DrugGroundingService({
    required this._egyptian,
    required this._openFda,
    required this._store,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;
  final EgyptianDrugService _egyptian;
  final OpenFdaService _openFda;
  final LocalKeyValueStore _store;
  final AssetBundle _bundle;

  final _details = <(String, String, String), DrugDetails>{};
  final _pendingDetails = <(String, String, String), Future<DrugDetails>>{};
  Future<Map<String, dynamic>>? _assetData;

  (String, String, String) _detailsKey(
    String brandName,
    String ingredient,
    List<String> formClues,
  ) => (
    DrugQueryNormalizer.productName(brandName),
    DrugQueryNormalizer.ingredientKey(ingredient),
    jsonEncode([
      brandName.trim().toLowerCase(),
      ...formClues.map((clue) => clue.trim().toLowerCase()),
    ]),
  );

  DrugDetails? cachedDetails(
    String brandName,
    String ingredient, {
    List<String> formClues = const [],
  }) => _details[_detailsKey(brandName, ingredient, formClues)];

  Future<DrugDetails> details(
    String brandName,
    String ingredient, {
    List<String> formClues = const [],
  }) async {
    final key = _detailsKey(brandName, ingredient, formClues);
    if (_details[key] case final result?) return result;
    return _pendingDetails.putIfAbsent(key, () async {
      try {
        if (_egyptian.isLocal) {
          final clues = formClues.join(' ');
          final original = await _egyptian.find(
            brandName,
            form: DosageForm.forPrescription(brandName, formClues),
            strength: EgyptianDrugService.concentration('$brandName $clues'),
            strengthText: clues,
            ingredientHint: ingredient,
          );
          final result = DrugDetails(
            _catalogueInfo(brandName, ingredient, original),
            original == null
                ? const []
                : List.unmodifiable(await _egyptian.alternativesFor(original)),
          );
          if (_details.length >= 64) _details.remove(_details.keys.first);
          _details[key] = result;
          return result;
        }
        final hint = key.$2;
        final prescribedForm = DosageForm.forPrescription(brandName, formClues);
        final grounded = ground(
          brandName,
          activeIngredientGuess: ingredient,
          form: prescribedForm,
          strength: EgyptianDrugService.concentration(
            '$brandName ${formClues.join(' ')}',
          ),
        );
        // A known ingredient lets the alternatives query start with the label
        // and price requests. Confirm it against the resolved local/remote name.
        final candidates = hint.isEmpty
            ? null
            : _alternativeCandidates(ingredient);
        final results = await Future.wait<Object>([grounded, ?candidates]);
        final info = results.first as GroundedDrugInfo;
        final resolved = DrugQueryNormalizer.ingredientKey(
          info.activeIngredient,
        );
        final form = DosageForm.forPrescription(brandName, [
          ...formClues,
          info.formDescription,
        ]);
        final matchesPrescription =
            prescribedForm == null || prescribedForm.accepts(form);
        final products = form == null || !form.canMatch || !matchesPrescription
            ? const <EgyptianDrug>[]
            : candidates != null && resolved == hint
            ? results[1] as List<EgyptianDrug>
            : await _alternativeCandidates(info.activeIngredient);
        final alternatives = EgyptianDrugService.matchingAlternatives(
          products,
          info.activeIngredient,
          excludeBrand: brandName,
          form: form,
        );
        final result = DrugDetails(info, List.unmodifiable(alternatives));
        if (_details.length >= 64) _details.remove(_details.keys.first);
        if (info.price != null || alternatives.isNotEmpty) {
          _details[key] = result;
        }
        return result;
      } finally {
        _pendingDetails.remove(key);
      }
    });
  }

  Future<List<EgyptianDrug>> _alternativeCandidates(String ingredient) async {
    try {
      final remote = await _egyptian
          .alternativeCandidates(ingredient)
          .onError((_, _) => <EgyptianDrug>[]);
      final catalogue =
          const {
            'tretinoin',
            'dexpanthenol',
          }.contains(DrugQueryNormalizer.ingredientKey(ingredient))
          ? await _products()
          : const <Map<String, dynamic>>[];
      return {
        for (final row in catalogue)
          (row['name'] as String).toLowerCase(): EgyptianDrug.fromJson(row),
        for (final row in remote) row.name.toLowerCase(): row,
      }.values.toList();
    } on Exception {
      // Price and label remain available when the alternatives endpoint fails.
      return const [];
    }
  }

  void close() {
    _egyptian.close();
    _openFda.close();
  }

  Future<GroundedDrugInfo> ground(
    String brandName, {
    String? activeIngredientGuess,
    DosageForm? form,
    double? strength,
  }) async {
    final query = brandName.trim();
    if (_egyptian.isLocal) {
      final drug = await _egyptian.find(
        query,
        form: form,
        strength: strength,
        ingredientHint: activeIngredientGuess ?? '',
      );
      return _catalogueInfo(query, activeIngredientGuess ?? '', drug);
    }
    strength ??= EgyptianDrugService.concentration(query);
    final cacheKey =
        'wasfa.drugGrounding.v4:${query.toLowerCase()}:${form?.name ?? ''}:$strength:${DrugQueryNormalizer.ingredientKey(activeIngredientGuess ?? '')}';
    final cached = await _store.read(cacheKey);
    if (cached != null) {
      try {
        return _fromCache(jsonDecode(cached));
      } on Exception {
        // Ignore invalid cached payload and refresh from sources.
      }
    }

    final egyptianFuture = _egyptian.find(
      query,
      form: form,
      strength: strength,
      catalogueForm: () async =>
          (await _offlineEgyptian(query, form: form, strength: strength))?.form,
    );
    final activeHint = activeIngredientGuess?.trim();
    final fdaFuture = _openFda.findLabel(
      activeHint != null && activeHint.isNotEmpty
          ? DrugQueryNormalizer.ingredientKey(activeHint)
          : query,
      route: form?.openFdaRoute,
    );
    EgyptianDrug? egyptian;
    OpenFdaDrugLabel? fda;
    try {
      final results = await Future.wait<Object?>([egyptianFuture, fdaFuture]);
      egyptian = results[0] as EgyptianDrug?;
      fda = results[1] as OpenFdaDrugLabel?;
    } on Exception {
      egyptian = await egyptianFuture.catchError((_) => null);
      fda = await fdaFuture.catchError((_) => null);
    }

    egyptian ??= await _offlineEgyptian(query, form: form, strength: strength);
    final active = egyptian?.activeIngredient.isNotEmpty == true
        ? DrugQueryNormalizer.ingredientKey(egyptian!.activeIngredient)
        : DrugQueryNormalizer.ingredientKey(
            activeHint?.isNotEmpty == true ? activeHint! : query,
          );

    final sources = <String>[
      if (egyptian != null) 'دليل الدواء المصري',
      if (fda != null) 'موثّق من openFDA',
      if (egyptian == null && fda == null) 'قاعدة محلية',
    ];
    final uses = egyptian?.uses ?? '';
    final info = GroundedDrugInfo(
      brandName: egyptian?.name.isNotEmpty == true ? egyptian!.name : query,
      arabicName: egyptian?.arabicName ?? '',
      activeIngredient: active,
      company: egyptian?.company ?? '',
      price: egyptian?.price,
      uses: uses,
      indications: fda?.indications ?? '',
      interactions: fda?.interactions ?? '',
      warnings: fda?.warnings ?? '',
      sources: sources,
      purposeAr: uses.isNotEmpty ? _twoSentencePurpose(uses) : '',
      purposeEn: fda?.indications.isNotEmpty == true
          ? _shortText(fda!.indications)
          : '',
      formDescription: egyptian == null
          ? ''
          : [
              egyptian.name,
              egyptian.arabicName,
              egyptian.formDescription,
              egyptian.uses,
            ].join(' '),
    );
    if (info.price != null) {
      await _store.write(cacheKey, jsonEncode(_toCache(info)));
    }
    return info;
  }

  GroundedDrugInfo _catalogueInfo(
    String brand,
    String ingredient,
    EgyptianDrug? drug,
  ) => GroundedDrugInfo(
    brandName: drug?.name ?? brand,
    arabicName: drug?.arabicName ?? '',
    activeIngredient: drug?.activeIngredient.isNotEmpty == true
        ? drug!.activeIngredient
        : ingredient,
    company: drug?.company ?? '',
    price: drug?.price,
    uses: '',
    indications: '',
    interactions: '',
    warnings: '',
    sources: [if (drug != null) 'دليل الدواء المصري'],
    purposeAr: '',
    purposeEn: '',
    formDescription: drug == null ? '' : '${drug.name} ${drug.arabicName}',
  );

  Future<Map<String, dynamic>> _catalogue() => _assetData ??= () async {
    try {
      final raw = await _bundle.loadString(drugKnowledgeAssetPath);
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic>
          ? decoded
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }();

  Future<List<Map<String, dynamic>>> _products() async {
    final products = (await _catalogue())['egyptianProducts'];
    return products is List
        ? products.whereType<Map<String, dynamic>>().toList()
        : const [];
  }

  Future<EgyptianDrug?> _offlineEgyptian(
    String query, {
    DosageForm? form,
    double? strength,
  }) async {
    try {
      final name = DrugQueryNormalizer.productName(query);
      for (final product in await _products()) {
        final aliases = (product['aliases'] as List).whereType<String>();
        if (!aliases.any(
          (alias) => name == DrugQueryNormalizer.productName(alias),
        )) {
          continue;
        }
        final candidate = EgyptianDrug.fromJson(product);
        if ((form == null || form.accepts(candidate.form)) &&
            (strength == null ||
                EgyptianDrugService.concentration(candidate.name) ==
                    strength)) {
          return candidate;
        }
      }
      final entries = (await _catalogue())['medicines'];
      if (entries is! List) return null;
      final wanted = DrugQueryNormalizer.normalize(query);
      for (final item in entries) {
        if (item is! Map<String, dynamic>) continue;
        final aliases = item['aliases'];
        if (aliases is List &&
            aliases.whereType<String>().any(
              (alias) => DrugQueryNormalizer.normalize(alias) == wanted,
            )) {
          final ingredients = item['ingredients'];
          return EgyptianDrug(
            name: (item['brandEn'] ?? query).toString(),
            arabicName: (item['brandAr'] ?? '').toString(),
            activeIngredient: ingredients is List
                ? ingredients.whereType<String>().join('+')
                : '',
            company: '',
            price: null,
            uses: (item['purposeAr'] ?? '').toString(),
          );
        }
      }
    } on Exception {
      // Offline fallback is optional when the asset cannot be loaded.
    }
    return null;
  }

  String _twoSentencePurpose(String uses) {
    final clean = _shortText(uses);
    final parts = clean
        .split(RegExp(r'[.!؟。]'))
        .where((s) => s.trim().isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return '';
    return '${parts.join('، ').trim().replaceAll(RegExp(r'[,،]$'), '')}.';
  }

  String _shortText(String value) {
    final clean = value
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[•]'), ' ')
        .trim();
    if (clean.length <= 700) return clean;
    return '${clean.substring(0, 700).trim()}…';
  }

  GroundedDrugInfo _fromCache(Map<String, dynamic> json) => GroundedDrugInfo(
    brandName: (json['brandName'] ?? '').toString(),
    arabicName: (json['arabicName'] ?? '').toString(),
    activeIngredient: (json['activeIngredient'] ?? '').toString(),
    company: (json['company'] ?? '').toString(),
    price: json['price'] is num ? (json['price'] as num).toDouble() : null,
    uses: (json['uses'] ?? '').toString(),
    indications: (json['indications'] ?? '').toString(),
    interactions: (json['interactions'] ?? '').toString(),
    warnings: (json['warnings'] ?? '').toString(),
    sources: (json['sources'] is List
        ? (json['sources'] as List).whereType<String>().toList(growable: false)
        : const <String>[]),
    purposeAr: (json['purposeAr'] ?? '').toString(),
    purposeEn: (json['purposeEn'] ?? '').toString(),
    formDescription: (json['formDescription'] ?? '').toString(),
  );

  Map<String, Object?> _toCache(GroundedDrugInfo info) => {
    'brandName': info.brandName,
    'arabicName': info.arabicName,
    'activeIngredient': info.activeIngredient,
    'company': info.company,
    'price': info.price,
    'uses': info.uses,
    'indications': info.indications,
    'interactions': info.interactions,
    'warnings': info.warnings,
    'sources': info.sources,
    'purposeAr': info.purposeAr,
    'purposeEn': info.purposeEn,
    'formDescription': info.formDescription,
  };
}

const drugKnowledgeAssetPath = 'assets/data/egypt_medicines_db.json';
