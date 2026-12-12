part of 'egyptian_drug_service.dart';

_EgyptianDrugIndex _parseCatalogue(Uint8List bytes) {
  final rows = _csvRows(utf8.decode(gzip.decode(bytes))).iterator;
  if (!rows.moveNext()) {
    throw const FormatException('Missing catalogue header.');
  }
  final header = rows.current;
  int column(String key) {
    final index = header.indexOf(key);
    if (index < 0) throw FormatException('Missing catalogue column: $key');
    return index;
  }

  final en = column('commercial_name_en');
  final ar = column('commercial_name_ar');
  final ingredient = column('scientific_name');
  final manufacturer = column('manufacturer');
  final drugClass = column('drug_class');
  final route = column('route');
  final price = column('price_egp');
  final products = <EgyptianDrug>[];
  while (rows.moveNext()) {
    final row = rows.current;
    if (row.length != header.length) {
      throw const FormatException('Invalid catalogue row.');
    }
    if (row[en].isEmpty && row[ar].isEmpty) continue;
    final form = DosageForm.forPrescription(row[en], [row[ar]]);
    final amount = double.tryParse(row[price]);
    products.add(
      EgyptianDrug(
        name: row[en],
        arabicName: row[ar],
        activeIngredient: row[ingredient],
        company: row[manufacturer],
        uses: '',
        drugClass: row[drugClass],
        price: amount != null && amount.isFinite && amount > 0 ? amount : null,
        catalogueRoute: EgyptianDrugRoute.forProduct(row[route], form),
      ),
    );
  }
  return _EgyptianDrugIndex(products);
}

Iterable<List<String>> _csvRows(String csv) sync* {
  var row = <String>[];
  var field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < csv.length; i++) {
    final char = csv[i];
    if (char == '"') {
      if (quoted && i + 1 < csv.length && csv[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (char == ',' || char == '\n' || char == '\r')) {
      row.add(field.toString().trim().replaceFirst('\ufeff', ''));
      field = StringBuffer();
      if (char != ',') {
        if (row.length > 1 || row.first.isNotEmpty) yield row;
        row = [];
        if (char == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') i++;
      }
    } else {
      field.write(char);
    }
  }
  if (quoted) throw const FormatException('Unterminated catalogue field.');
  if (row.isNotEmpty || field.isNotEmpty) {
    yield [...row, field.toString().trim()];
  }
}

class _EgyptianDrugIndex {
  _EgyptianDrugIndex(List<EgyptianDrug> products) {
    for (final drug in products) {
      final row = _Product(drug);
      for (final name in row.names) {
        _names.putIfAbsent(name, () => []).add(row);
        for (final token in name.split(' ')) {
          _tokens.putIfAbsent(token, () => {}).add(row);
        }
        for (final pair in _pairs(name.split(' ').first)) {
          _similar.putIfAbsent(pair, () => {}).add(row);
        }
      }
      if (row.ingredient.isNotEmpty) {
        _ingredients.putIfAbsent(row.ingredient, () => []).add(row);
      }
      if (row.drugClass.isNotEmpty) {
        _classes.putIfAbsent(row.drugClass, () => []).add(row);
      }
    }
  }

  final _names = <String, List<_Product>>{};
  final _tokens = <String, Set<_Product>>{};
  final _similar = <String, Set<_Product>>{};
  final _ingredients = <String, List<_Product>>{};
  final _classes = <String, List<_Product>>{};

  List<EgyptianDrug> ingredientMatches(String value) =>
      (_ingredients[DrugQueryNormalizer.ingredientKey(value)] ?? [])
          .map((row) => row.drug)
          .toList();

  List<EgyptianDrug> search(String query) => _ranked(
    query,
    null,
    null,
    '',
    '',
  ).map((match) => match.row.drug).toList();

  EgyptianDrug? find(
    String query,
    DosageForm? form,
    double? strength,
    String strengthText,
    String hint,
  ) {
    final ranked = _ranked(query, form, strength, strengthText, hint);
    if (ranked.isEmpty) return null;
    final best = ranked.first;
    if (best.nameScore < 75 &&
        ranked
            .skip(1)
            .any(
              (other) =>
                  other.score == best.score &&
                  other.row.brand != best.row.brand,
            )) {
      return null;
    }
    return best.row.drug;
  }

  List<({int score, int nameScore, _Product row})> _ranked(
    String query,
    DosageForm? form,
    double? strength,
    String strengthText,
    String hint,
  ) {
    final name = _productText(query);
    if (name.isEmpty) return [];
    final base = _baseName(query);
    final first = base.split(' ').first;
    final exact = {...?_names[name], ...?_names[base]};
    final common = {...exact, ...?_tokens[first]};
    final related = common.isNotEmpty
        ? common
        : {for (final pair in _pairs(first)) ...?_similar[pair]};
    final wantedForm = form ?? DosageForm.forPrescription(query, const []);
    final route = EgyptianDrugRoute.forProduct('', wantedForm);
    final percent = strength ?? EgyptianDrugService.concentration(query);
    final dose = _strengths('$query $strengthText');
    final ingredient = DrugQueryNormalizer.ingredientKey(hint);
    final matches = <({int score, int nameScore, _Product row})>[];
    for (final row in related) {
      if (route != null && row.drug.catalogueRoute != route) continue;
      if (wantedForm != null &&
          wantedForm.canMatch &&
          row.form != null &&
          !wantedForm.accepts(row.form)) {
        continue;
      }
      final nameScore = row.names.contains(name)
          ? 100
          : row.names.contains(base)
          ? 92
          : row.names.any((value) => value.startsWith('$base '))
          ? 75
          : base.length >= 5 && row.names.any((value) => value.startsWith(base))
          ? 65
          : row.names.any((value) => ' $value '.contains(' $base '))
          ? 60
          : first.length >= 5 &&
                row.names.any(
                  (value) => _oneEdit(first, value.split(' ').first),
                )
          ? 40
          : 0;
      if (nameScore == 0) continue;
      final selectedStrength = percent == null
          ? dose.isNotEmpty && row.strengths.containsAll(dose)
          : row.percent == percent;
      matches.add((
        score:
            nameScore * 10 +
            (selectedStrength ? 150 : 0) +
            (wantedForm != null && row.form == wantedForm ? 25 : 0) +
            (ingredient.isNotEmpty && row.ingredient == ingredient ? 20 : 0) -
            (row.drug.name.toUpperCase().contains('(N/A)') ? 3 : 0),
        nameScore: nameScore,
        row: row,
      ));
    }
    matches.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score != 0 ? score : a.row.drug.name.compareTo(b.row.drug.name);
    });
    return matches;
  }

  List<EgyptianDrug> alternativesFor(EgyptianDrug original) {
    final source = _Product(original);
    final route = original.catalogueRoute;
    if (route == null || source.ingredient.isEmpty) return const [];

    List<EgyptianDrug> select(
      List<_Product> candidates,
      int limit, {
      bool therapeutic = false,
    }) {
      final eligible = candidates
          .where(
            (row) =>
                row.drug.catalogueRoute == route &&
                row.drug.price != null &&
                row.brand != source.brand &&
                !row.drug.name.toUpperCase().contains('(N/A)') &&
                (source.form == null || row.form == source.form) &&
                (route != EgyptianDrugRoute.injection ||
                    source.form?.canMatch == true) &&
                (!therapeutic ||
                    (row.ingredient.isNotEmpty &&
                        row.ingredient != source.ingredient &&
                        (source.form?.canMatch == true ||
                            route == EgyptianDrugRoute.otic ||
                            route == EgyptianDrugRoute.vaginal ||
                            route == EgyptianDrugRoute.rectal))),
          )
          .toList();
      eligible.sort((a, b) => a.drug.price!.compareTo(b.drug.price!));
      final seen = <(String, double?, String)>{};
      return eligible
          .where(
            (row) =>
                seen.add((row.brand, row.percent, row.strengths.join('+'))),
          )
          .take(limit)
          .map((row) => therapeutic ? row.drug.asTherapeuticOption() : row.drug)
          .toList();
    }

    final matching = select(_ingredients[source.ingredient] ?? [], 5);
    if (matching.isNotEmpty ||
        source.drugClass.isEmpty ||
        const {
          'other',
          'unknown',
          'n a',
          'others',
        }.contains(source.drugClass)) {
      return matching;
    }
    return select(_classes[source.drugClass] ?? [], 3, therapeutic: true);
  }
}

class _Product {
  _Product(this.drug)
    : brand = _baseName(drug.name.isEmpty ? drug.arabicName : drug.name),
      names = {
        for (final label in [drug.name, drug.arabicName]) ...[
          _productText(label),
          _baseName(label),
        ],
      }..remove(''),
      ingredient = DrugQueryNormalizer.ingredientKey(drug.activeIngredient),
      drugClass = DrugQueryNormalizer.normalize(drug.drugClass),
      form = drug.form,
      percent = EgyptianDrugService.concentration(drug.name),
      strengths = _strengths(drug.name);
  final EgyptianDrug drug;
  final String brand;
  final Set<String> names;
  final String ingredient, drugClass;
  final DosageForm? form;
  final double? percent;
  final Set<String> strengths;
}

String _productText(String value) => DrugQueryNormalizer.productName(value);

final _presentation = RegExp(
  r'[0-9٠-٩]|(?:^|\s)(?:ophthalmic|eye drops?|eye ointment|topical|cream|ointment|gel|lotion|syrup|suspension|tabs?\b|tablets?\b|caps?\b|capsules?\b|injection|ampoules?|vials?|كريم|مرهم|جل|لوسيون|لوشن|قطرة|قطره|شراب|أقراص|اقراص|كبسول|أمبول|امبول)(?=\s|\.|$)',
  caseSensitive: false,
);

String _baseName(String value) {
  final presentation = _presentation.firstMatch(value);
  return _productText(
    presentation == null ? value : value.substring(0, presentation.start),
  );
}

Set<String> _strengths(String value) {
  final text = value.toLowerCase().replaceAllMapped(
    RegExp('[٠-٩]'),
    (match) => (match[0]!.codeUnitAt(0) - 0x660).toString(),
  );
  return RegExp(r'(\d+(?:[.,٫]\d+)?)\s*(mcg|mg|ملجم|مجم|ميكروجرام)')
      .allMatches(text)
      .map((match) {
        final raw = match[1]?.replaceAll(RegExp('[,٫]'), '.');
        final parsed = raw == null ? null : double.tryParse(raw);
        if (parsed == null) return null;
        final unit = ['mcg', 'ميكروجرام'].contains(match[2]) ? 1 : 1000;
        return (parsed * unit).toString();
      })
      .whereType<String>()
      .toSet();
}

Iterable<String> _pairs(String value) sync* {
  for (var i = 0; i + 1 < value.length; i++) {
    yield value.substring(i, i + 2);
  }
}

bool _oneEdit(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  if (a.length > b.length) return _oneEdit(b, a);
  var i = 0;
  var j = 0;
  var edits = 0;
  while (i < a.length) {
    if (a[i] == b[j]) {
      i++;
      j++;
    } else {
      if (++edits > 1) return false;
      if (a.length == b.length) i++;
      j++;
    }
  }
  return true;
}
