import 'package:flutter_test/flutter_test.dart';
import 'package:wasfa/core/medicines/dosage_form.dart';
import 'package:wasfa/core/medicines/drug_grounding_service.dart';
import 'package:wasfa/core/medicines/drug_query_normalizer.dart';
import 'package:wasfa/core/medicines/egyptian_drug_service.dart';
import 'package:wasfa/core/medicines/openfda_service.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalogue = EgyptianDrugService();
  for (final (arabic, english, route, price) in [
    ('أكراتين', 'Acretin', EgyptianDrugRoute.topical, 43),
    ('بيبانثِين', 'Bepanthen', EgyptianDrugRoute.topical, 215),
    ('بوليفريش', 'Poly Fresh', EgyptianDrugRoute.ophthalmic, 75),
    ('كونجستال', 'Congestal', EgyptianDrugRoute.oralSolid, 50),
    ('بانتوبرازول', 'Pantoprazole', EgyptianDrugRoute.oralSolid, 90),
  ]) {
    test(
      'real catalogue finds $english in both languages, with sorted alternatives',
      () async {
        final form = switch (english) {
          'Bepanthen' => DosageForm.cream,
          'Congestal' => DosageForm.tablet,
          _ => null,
        };
        final percentage = english == 'Acretin' ? 0.05 : null;
        final en = (await catalogue.find(
          english,
          form: form,
          strength: percentage,
        ))!;
        final ar = (await catalogue.find(
          arabic,
          form: form,
          strength: percentage,
        ))!;
        expect(ar.name, en.name);
        expect(en.price, price);
        expect(en.catalogueRoute, route);
        final alternatives = await catalogue.alternativesFor(en);
        expect(alternatives, isNotEmpty);
        expect(alternatives.length, lessThanOrEqualTo(5));
        final prices = alternatives.map((drug) => drug.price!).toList();
        expect(prices, [...prices]..sort());
        for (final drug in alternatives) {
          expect(drug.catalogueRoute, route);
          expect(drug.name, isNot(contains('ADANT')));
          expect(drug.therapeuticOnly, isFalse);
          expect(
            DrugQueryNormalizer.ingredientKey(drug.activeIngredient),
            DrugQueryNormalizer.ingredientKey(en.activeIngredient),
          );
        }
        if (english == 'Poly Fresh') {
          expect(
            alternatives.every((drug) => drug.form == DosageForm.eyeDrops),
            isTrue,
          );
        }
        final example = switch (english) {
          'Acretin' => ('ACNE FREE', 27.0),
          'Bepanthen' => ('ADCOPANTIN', 12.0),
          'Poly Fresh' => ('HYALOPTIC', 48.0),
          _ => null,
        };
        if (example != null) {
          expect(
            alternatives.any(
              (drug) =>
                  drug.name.startsWith(example.$1) && drug.price == example.$2,
            ),
            isTrue,
          );
        }
      },
    );
  }

  test('details load offline and bypass the old saved price', () async {
    final store = _MemoryStore();
    await store.write(
      'wasfa.drugGrounding.v3:poly fresh::null:sodium hyaluronate',
      '{"price":999}',
    );
    final service = DrugGroundingService(
      egyptian: catalogue,
      openFda: OpenFdaService(
        client: MockClient(
          (_) async => fail('Offline details must not issue HTTP requests'),
        ),
      ),
      store: store,
    );
    addTearDown(service.close);
    final details = await service.details('Poly Fresh', 'sodium hyaluronate');
    expect(details.info.price, 75);
    expect(details.alternatives, isNotEmpty);
    expect(
      service.cachedDetails('Poly Fresh', 'sodium hyaluronate'),
      same(details),
    );
  });

  test('therapeutic suggestions are labelled and stay within the same route and form', () async {
    EgyptianDrug product(
      String name,
      String ingredient,
      EgyptianDrugRoute? route,
    ) => EgyptianDrug(
      name: name,
      arabicName: '',
      activeIngredient: ingredient,
      company: '',
      price: 20,
      uses: '',
      drugClass: 'ANTI ACNE',
      catalogueRoute: route,
    );
    final original = product(
      'Example cream',
      'ingredient A',
      EgyptianDrugRoute.topical,
    );
    final sameRoute = product(
      'Other cream',
      'ingredient B',
      EgyptianDrugRoute.topical,
    );
    final wrongRoute = product(
      'Other injection',
      'ingredient A',
      EgyptianDrugRoute.injection,
    );
    final ambiguous = product('Unclear', 'ingredient A', null);
    final mock = EgyptianDrugService(
      products: [original, sameRoute, wrongRoute, ambiguous],
    );
    final result = (await mock.alternativesFor(original)).single;
    expect(result.therapeuticOnly, isTrue);
    expect(result.name, contains('Ask a pharmacist'));
    expect(result.arabicName, contains('استشر الصيدلي'));
    expect(result.catalogueRoute, EgyptianDrugRoute.topical);
  });
}

class _MemoryStore implements LocalKeyValueStore {
  final _data = <String, String>{};
  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> remove(String key) async => _data.remove(key);
  @override
  Future<void> clearWasfaData() async => _data.clear();
}
