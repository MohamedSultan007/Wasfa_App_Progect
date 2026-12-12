import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:http/http.dart' as http;

import 'dosage_form.dart';
import 'drug_query_normalizer.dart';

part 'egyptian_drug_index.dart';

class EgyptianDrug {
  const EgyptianDrug({
    required this.name,
    required this.arabicName,
    required this.activeIngredient,
    required this.company,
    required this.price,
    required this.uses,
    this.slug = '',
    this.formDescription = '',
    this.catalogueRoute,
    this.drugClass = '',
    this.therapeuticOnly = false,
  });
  final String name;
  final String arabicName;
  final String activeIngredient;
  final String company;
  final double? price;
  final String uses;
  final String slug;
  final String formDescription;
  final EgyptianDrugRoute? catalogueRoute;
  final String drugClass;
  final bool therapeuticOnly;

  EgyptianDrug asTherapeuticOption() => EgyptianDrug(
    name: '$name — Same therapeutic class. Ask a pharmacist before switching.',
    arabicName:
        '${arabicName.isEmpty ? name : arabicName} — من نفس المجموعة العلاجية. استشر الصيدلي قبل التبديل.',
    activeIngredient: activeIngredient,
    company: company,
    price: price,
    uses: uses,
    slug: slug,
    formDescription: formDescription,
    catalogueRoute: catalogueRoute,
    drugClass: drugClass,
    therapeuticOnly: true,
  );

  DosageForm? get form =>
      DosageForm.forPrescription(name, [arabicName, formDescription, uses]);

  factory EgyptianDrug.fromJson(Map<String, dynamic> json) {
    double? parsePrice(Object? value) => value == null
        ? null
        : double.tryParse(value.toString().replaceAll(',', '.'));
    return EgyptianDrug(
      name: (json['name'] ?? '').toString().trim(),
      arabicName: (json['arabic'] ?? '').toString().trim(),
      activeIngredient: (json['active'] ?? '').toString().trim(),
      company: (json['company'] ?? '').toString().trim(),
      price: parsePrice(json['price']),
      uses: (json['uses'] ?? '').toString().trim(),
      slug: (json['slug'] ?? '').toString().trim(),
      formDescription: [
        for (final key in [
          'route',
          'dosage_form',
          'dosageForm',
          'form',
          'description',
        ])
          ?json[key],
      ].join(' '),
    );
  }
}

class EgyptianDrugService {
  EgyptianDrugService({this._client, List<EgyptianDrug>? products})
    : _inMemory = products == null ? null : _EgyptianDrugIndex(products);

  static const assetPath = 'assets/data/egyptian_drugs.csv.gz';
  static Future<_EgyptianDrugIndex>? _shared;
  final http.Client? _client;
  final _EgyptianDrugIndex? _inMemory;

  bool get isLocal => _client == null;
  void close() => _client?.close();

  Future<_EgyptianDrugIndex> _index() async {
    if (_inMemory case final local?) return local;
    return _shared ??= _load();
  }

  static Future<_EgyptianDrugIndex> _load() async {
    try {
      final data = await rootBundle.load(assetPath);
      return await compute(
        _parseCatalogue,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } catch (_) {
      _shared = null;
      rethrow;
    }
  }

  Future<List<EgyptianDrug>> alternativesFor(EgyptianDrug original) async =>
      (await _index()).alternativesFor(original);

  Future<List<EgyptianDrug>> search(String query, {int limit = 5}) async {
    final client = _client;
    if (client == null) {
      return (await _index()).search(query).take(limit).toList();
    }
    final normalized = DrugQueryNormalizer.normalize(query);
    if (normalized.isEmpty) return const [];
    final uri =
        Uri.parse(
          'https://eg-drugs-api.mahmoudfalous.workers.dev/v1/search',
        ).replace(
          queryParameters: {'q': normalized, 'page': '1', 'limit': '$limit'},
        );
    final response = await client.get(uri).timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return const [];
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['results'] is! List) {
      return const [];
    }
    return (decoded['results'] as List)
        .whereType<Map<String, dynamic>>()
        .map(EgyptianDrug.fromJson)
        .toList(growable: false);
  }

  static double? concentration(String text) {
    final localized = text.replaceAllMapped(
      RegExp('[٠-٩]'),
      (match) => (match[0]!.codeUnitAt(0) - 0x660).toString(),
    );
    final match = RegExp(r'(\d+(?:[.,٫]\d+)?)\s*[%٪]').firstMatch(localized);
    return match == null
        ? null
        : double.tryParse(match[1]!.replaceAll(RegExp('[,٫]'), '.'));
  }

  Future<EgyptianDrug?> find(
    String query, {
    DosageForm? form,
    double? strength,
    String strengthText = '',
    String ingredientHint = '',
    Future<DosageForm?> Function()? catalogueForm,
  }) async {
    if (isLocal) {
      return (await _index()).find(
        query,
        form,
        strength,
        strengthText,
        ingredientHint,
      );
    }
    final wanted = DosageForm.isPolyFresh(query)
        ? 'polyfresh'
        : DrugQueryNormalizer.productName(query);
    var results = await search(wanted);
    if (results.isEmpty && wanted.contains(' ')) {
      final shorter = wanted.split(' ').first;
      if (shorter.length >= 5) results = await search(shorter);
    }
    strength ??= concentration(query);
    final matches = results.where(
      (result) =>
          result.matchesBrand(wanted) &&
          (strength == null || concentration(result.name) == strength),
    );
    final compatible = matches
        .where((result) => form == null || form.accepts(result.form))
        .toList();
    if (compatible.map((drug) => drug.form).toSet().length > 1) {
      final preferred = await catalogueForm?.call();
      return compatible
          .where((drug) => preferred != null && drug.form == preferred)
          .firstOrNull;
    }
    return compatible.firstOrNull ??
        matches.where((result) => result.form == null).firstOrNull;
  }

  Future<List<EgyptianDrug>> alternativeCandidates(
    String activeIngredient,
  ) async {
    if (isLocal) return (await _index()).ingredientMatches(activeIngredient);
    final primary = DrugQueryNormalizer.ingredientKey(activeIngredient)
        .split('+')
        .first;
    if (primary.isEmpty) return const [];
    if (primary != 'dexpanthenol') return search(primary, limit: 60);
    final matches = await Future.wait([
      for (final alias in [
        'dexpanthenol',
        'dexapanthenol',
        'panthenol',
        'macro panthenol',
      ])
        search(alias, limit: 60).onError((_, _) => const []),
    ]);
    return {
      for (final drug in matches.expand((group) => group)) drug.name: drug,
    }.values.toList();
  }

  Future<List<EgyptianDrug>> findAlternatives(
    String activeIngredient, {
    String? excludeBrand,
    DosageForm? form,
  }) async {
    if (isLocal) {
      if (excludeBrand == null || excludeBrand.isEmpty) return const [];
      final original = await find(
        excludeBrand,
        form: form,
        ingredientHint: activeIngredient,
      );
      if (original == null ||
          DrugQueryNormalizer.ingredientKey(original.activeIngredient) !=
              DrugQueryNormalizer.ingredientKey(activeIngredient)) {
        return const [];
      }
      return alternativesFor(original);
    }
    final expected =
        form ?? DosageForm.forPrescription(excludeBrand ?? '', const []);
    if (expected == null || !expected.canMatch) return const [];
    return matchingAlternatives(
      await alternativeCandidates(activeIngredient),
      activeIngredient,
      excludeBrand: excludeBrand,
      form: expected,
    );
  }

  static List<EgyptianDrug> matchingAlternatives(
    List<EgyptianDrug> results,
    String activeIngredient, {
    String? excludeBrand,
    required DosageForm? form,
  }) {
    if (form == null || !form.canMatch) return const [];
    final exclude = DrugQueryNormalizer.normalize(excludeBrand ?? '');
    final ingredient = DrugQueryNormalizer.ingredientKey(activeIngredient);
    if (ingredient.isEmpty) return const [];
    final alternatives = results
        .where(
          (drug) =>
              DrugQueryNormalizer.ingredientKey(drug.activeIngredient) ==
                  ingredient &&
              (exclude.isEmpty || !drug.matchesBrand(exclude)) &&
              drug.form == form,
        )
        .toList();
    alternatives.sort((a, b) {
      if (a.price == null) return b.price == null ? 0 : 1;
      if (b.price == null) return -1;
      return a.price!.compareTo(b.price!);
    });
    return alternatives;
  }
}

extension on EgyptianDrug {
  bool matchesBrand(String normalizedBrand) => [name, arabicName].any((name) {
    String normalize(String value) =>
        DrugQueryNormalizer.productName(value)
            .replaceFirst(RegExp(r'^poly fresh(?= |$)'), 'polyfresh')
            .replaceFirst(RegExp(r'^بولي فريش(?= |$)'), 'polyfresh');
    final normalized = normalize(name);
    final wanted = normalize(normalizedBrand);
    if (normalized == wanted) return true;
    if (!normalized.startsWith('$wanted ')) return false;
    final suffix = normalized.substring(wanted.length + 1);
    return !RegExp(r'^(?:plus|extra|advance|forte|بلس|اكسترا|فورت)(?: |$)')
        .hasMatch(suffix);
  });
}
