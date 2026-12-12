import 'dart:convert';

import 'package:http/http.dart' as http;

import 'drug_query_normalizer.dart';

class OpenFdaDrugLabel {
  const OpenFdaDrugLabel({
    required this.indications,
    required this.interactions,
    required this.warnings,
    required this.genericNames,
  });
  final String indications;
  final String interactions;
  final String warnings;
  final List<String> genericNames;
}

class OpenFdaService {
  OpenFdaService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  void close() => _client.close();

  Future<OpenFdaDrugLabel?> findLabel(
    String activeIngredient, {
    String? route,
  }) async {
    final primary = DrugQueryNormalizer.primaryIngredient(activeIngredient);
    if (primary.isEmpty) return null;
    var label = await _search('openfda.generic_name', primary, route);
    label ??= await _search('openfda.substance_name', primary, route);
    return label;
  }

  Future<OpenFdaDrugLabel?> _search(
    String field,
    String ingredient,
    String? route,
  ) async {
    final routeFilter = route == null ? '' : ' AND openfda.route:"$route"';
    final uri = Uri.https('api.fda.gov', '/drug/label.json', {
      'search': '$field:"${ingredient.replaceAll('"', '')}"$routeFilter',
      'limit': '1',
    });
    try {
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['results'] is! List) {
        return null;
      }
      final results = decoded['results'] as List;
      if (results.isEmpty || results.first is! Map<String, dynamic>) {
        return null;
      }
      final result = results.first as Map<String, dynamic>;
      String fieldText(String key) {
        final value = result[key];
        if (value is List) {
          return value
              .whereType<String>()
              .join(' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
        }
        return value is String
            ? value.replaceAll(RegExp(r'\s+'), ' ').trim()
            : '';
      }

      final openfda = result['openfda'];
      final genericNames = openfda is Map<String, dynamic>
          ? (openfda['generic_name'] is List
                ? (openfda['generic_name'] as List).whereType<String>().toList(
                    growable: false,
                  )
                : const <String>[])
          : const <String>[];
      return OpenFdaDrugLabel(
        indications: fieldText('indications_and_usage'),
        interactions: fieldText('drug_interactions'),
        warnings: fieldText('warnings_and_cautions').isNotEmpty
            ? fieldText('warnings_and_cautions')
            : fieldText('warnings'),
        genericNames: genericNames,
      );
    } on Exception {
      return null;
    }
  }
}
