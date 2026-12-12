enum DosageForm {
  eyeDrops,
  eyeOintment,
  eyeGel,
  eyeSuspension,
  ophthalmicUnspecified,
  injection,
  jointInjection,
  intravenousInjection,
  intramuscularInjection,
  subcutaneousInjection,
  tablet,
  modifiedReleaseTablet,
  capsule,
  modifiedReleaseCapsule,
  oralDrops,
  oralSolution,
  oralSuspension,
  cream,
  ointment,
  gel,
  lotion,
  topicalUnspecified,
  nasalSpray,
  inhaler,
  nebuliserSolution,
  suppository;

  bool get isOral => switch (this) {
    tablet ||
    modifiedReleaseTablet ||
    capsule ||
    modifiedReleaseCapsule ||
    oralDrops ||
    oralSolution ||
    oralSuspension => true,
    _ => false,
  };

  // A package described only as an injection has no confirmed route.
  bool get canMatch =>
      this != injection &&
      this != topicalUnspecified &&
      this != ophthalmicUnspecified;

  bool accepts(DosageForm? form) =>
      this == form ||
      (!canMatch && openFdaRoute != null && form?.openFdaRoute == openFdaRoute);

  String? get openFdaRoute => switch (this) {
    eyeDrops ||
    eyeOintment ||
    eyeGel ||
    eyeSuspension ||
    ophthalmicUnspecified => 'OPHTHALMIC',
    jointInjection => 'INTRA-ARTICULAR',
    intravenousInjection => 'INTRAVENOUS',
    intramuscularInjection => 'INTRAMUSCULAR',
    subcutaneousInjection => 'SUBCUTANEOUS',
    tablet ||
    modifiedReleaseTablet ||
    capsule ||
    modifiedReleaseCapsule ||
    oralDrops ||
    oralSolution ||
    oralSuspension => 'ORAL',
    cream || ointment || gel || lotion || topicalUnspecified => 'TOPICAL',
    nasalSpray => 'NASAL',
    inhaler || nebuliserSolution => 'RESPIRATORY (INHALATION)',
    suppository => 'RECTAL',
    injection => null,
  };

  static RegExp _words(String words) => RegExp(
    '(?:^| )($words)'
    r'(?= |$)',
  );

  static final _eye = _words(
    'ophthalmic|eyedrops?|eye (?:drops?|ointments?|gels?|solutions?)|'
    'drops? (?:for|in) (?:the )?eyes?|للعيون|للعين(?:ين)?|'
    '(?:قطر[هة]|قطرات|نقط|مرهم|جل|محلول) (?:عين|عيون|العين)|عيني(?:ه|ة)?',
  );
  static final _drops = _words(
    'drops?|eyedrops?|قطره|قطرة|قطرات|نقطه|نقطة|نقط',
  );
  static final _ointment = _words('ointments?|مرهم');
  static final _cream = _words('creams?|كريم');
  static final _gel = _words('gels?|جل|جيل');
  static final _lotion = _words('lotions?|لوشن');
  static final _topical = _words(
    'topical|dermal|موضعي(?:ة|ه)?|للبشر[هة]|للجلد|تقشير|مرطب|دهان',
  );
  static final _solution = _words('solution|محلول');
  static final _oral = _words('oral|by mouth|فموي(?:ة|ه)?|(?:ل|ال)?فم');
  static final _tablet = _words('tabs?|tablets?|قرص|اقراص|حبه|حبة');
  static final _capsule = _words('caps?|capsules?|كبسول[هة]?|كبسولات');
  static final _modified = _words(
    'sr|xr|er|cr|mr|xl|retard|modified release|slow release|extended release|'
    'sustained release|controlled release|prolonged release|ممتد المفعول',
  );
  static final _specialTablet = _words(
    'effervescent|chewable|dispersible|sublingual|buccal|'
    'delayed release|enteric coated|gastro resistant|فوار|للمضغ|تحت اللسان',
  );
  static final _syrup = _words('syrup|شراب');
  static final _suspension = _words('susp|suspensions?|معلق');
  static final _injection = _words(
    'inject(?:able|ions?)?|amps?|ampoules?|ampules?|vials?|syringes?|'
    'parenteral|im|iv|sc|sq|s c|i m|i v|'
    'حقن|للحقن|حقن[هة]|امبول(?:ات)?|فيال|سرنج[هة]|ابره|ابرة',
  );
  static final _joint = _words(
    'intra articular|intraarticular|joint injection|للمفصل|بالمفصل|للمفاصل|داخل المفصل',
  );
  static final _iv = _words(
    'iv|i v|intravenous|للوريد|وريدي(?:ة|ه)?|في الوريد',
  );
  static final _im = _words('im|i m|intramuscular|للعضل|عضلي(?:ة|ه)?|في العضل');
  static final _sc = _words('sc|sq|s c|subcutaneous|تحت الجلد');
  static final _nasal = _words('nasal|intranasal|لل?انف|انف|انفي(?:ة|ه)?');
  static final _spray = _words('sprays?|بخاخ|بخاخة|بخاخات|بخاخ[هة] انفي[هة]');
  static final _breathing = _words('inhalation|inhalers?|استنشاق|للاستنشاق');
  static final _nebuliser = _words(
    'nebulis(?:er|ation)|nebuliz(?:er|ation)|نيبولايزر',
  );
  static final _suppository = _words(
    'supp|suppositor(?:y|ies)|لبوس|تحاميل|تحميل[هة]',
  );
  static final _rectal = _words('rectal|للشرج|شرجي(?:ة|ه)?');
  static final _otherRoute = _words(
    'otic|auricular|ears?|للاذن|اذن|الاذن|vaginal|مهبلي(?:ة|ه)?|للمهبل|'
    'transdermal|patch(?:es)?|لصق[هة]|plaster|intravitreal|intraocular|'
    'irrigation|غسول|داخل العين',
  );
  static final _diacritics = RegExp(r'[\u064B-\u065F\u0670ـ]');
  static final _separators = RegExp(r'[^a-z0-9\u0621-\u064A]+');
  static final _alef = RegExp('[أإآ]');

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(_diacritics, '')
      .replaceAll(_alef, 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll(_separators, ' ')
      .trim();

  static bool hasNonOralClue(String brand, Iterable<String> description) {
    if (isPolyFresh(brand)) return true;
    final clues = [brand, ...description];
    if (infer(clues)?.isOral == false) return true;
    final text = _normalize(clues.join(' '));
    return _eye.hasMatch(text) ||
        _nasal.hasMatch(text) ||
        _rectal.hasMatch(text) ||
        _breathing.hasMatch(text) ||
        _injection.hasMatch(text) ||
        _otherRoute.hasMatch(text) ||
        (_drops.hasMatch(text) && !_oral.hasMatch(text));
  }

  static DosageForm? infer(Iterable<String> clues) {
    final text = _normalize(clues.join(' '));
    if (_otherRoute.hasMatch(text) || _specialTablet.hasMatch(text)) {
      return null;
    }
    final eye = _eye.hasMatch(text);
    final topical = _topical.hasMatch(text);
    final nasal = _nasal.hasMatch(text);
    final joint = _joint.hasMatch(text);
    final iv = _iv.hasMatch(text);
    final im = _im.hasMatch(text);
    final sc = _sc.hasMatch(text);
    final routes = [joint, iv, im, sc].where((found) => found).length;
    if (routes > 1) return null;
    final oral = _oral.hasMatch(text);
    final modified = _modified.hasMatch(text);
    final suspension = _suspension.hasMatch(text);
    final candidates = [
      if (eye &&
          !suspension &&
          (_drops.hasMatch(text) || _solution.hasMatch(text)))
        eyeDrops,
      if (eye && _ointment.hasMatch(text)) eyeOintment,
      if (eye && _gel.hasMatch(text)) eyeGel,
      if (eye && suspension) eyeSuspension,
      if (joint) jointInjection,
      if (iv) intravenousInjection,
      if (im) intramuscularInjection,
      if (sc) subcutaneousInjection,
      if (routes == 0 && _injection.hasMatch(text)) injection,
      if (_tablet.hasMatch(text)) modified ? modifiedReleaseTablet : tablet,
      if (_capsule.hasMatch(text)) modified ? modifiedReleaseCapsule : capsule,
      if (oral && _drops.hasMatch(text)) oralDrops,
      if (_syrup.hasMatch(text) || (oral && _solution.hasMatch(text)))
        oralSolution,
      if (suspension &&
          !eye &&
          !nasal &&
          routes == 0 &&
          !_injection.hasMatch(text) &&
          !_breathing.hasMatch(text))
        oralSuspension,
      if (!eye && _ointment.hasMatch(text)) ointment,
      if (_cream.hasMatch(text)) cream,
      if (!eye && _gel.hasMatch(text)) gel,
      if (_lotion.hasMatch(text)) lotion,
      if (nasal && _spray.hasMatch(text)) nasalSpray,
      if (_nebuliser.hasMatch(text)) nebuliserSolution,
      if (!nasal && !_nebuliser.hasMatch(text) && _breathing.hasMatch(text))
        inhaler,
      if (_suppository.hasMatch(text)) suppository,
    ];
    if (candidates.isEmpty) {
      if (eye) return ophthalmicUnspecified;
      if (topical) return topicalUnspecified;
    }
    if (candidates.length != 1) return null;
    final result = candidates.single;
    if ((eye && result.openFdaRoute != 'OPHTHALMIC') ||
        (nasal && result != nasalSpray) ||
        (_rectal.hasMatch(text) && result != suppository) ||
        (topical && result.openFdaRoute != 'TOPICAL' && !eye) ||
        (oral && !result.isOral)) {
      return null;
    }
    return result;
  }

  // Egyptian Drug Authority circular 23/2023 lists Polyfresh ophthalmic solution.
  static bool isPolyFresh(String brand) {
    final name = _normalize(brand).replaceAll(' ', '');
    return const {'polyfresh', 'بوليفريش'}.contains(name);
  }

  static DosageForm? forPrescription(
    String brand,
    Iterable<String> description,
  ) {
    final clues = [brand, ...description];
    // The verified brand adds eye-drop evidence. Conflicting directions still
    // make the complete result ambiguous.
    if (isPolyFresh(brand)) clues.add('ophthalmic solution');
    return infer(clues);
  }
}

enum EgyptianDrugRoute {
  oralSolid,
  oralLiquid,
  effervescent,
  topical,
  ophthalmic,
  injection,
  inhalation,
  nasal,
  otic,
  rectal,
  vaginal,
  mouth,
  soap;

  static EgyptianDrugRoute? forProduct(String raw, DosageForm? form) {
    final inferred = switch (form) {
      DosageForm.tablet ||
      DosageForm.capsule ||
      DosageForm.modifiedReleaseTablet ||
      DosageForm.modifiedReleaseCapsule => oralSolid,
      DosageForm.oralDrops ||
      DosageForm.oralSolution ||
      DosageForm.oralSuspension => oralLiquid,
      DosageForm.cream ||
      DosageForm.gel ||
      DosageForm.lotion ||
      DosageForm.ointment ||
      DosageForm.topicalUnspecified => topical,
      DosageForm.eyeDrops ||
      DosageForm.eyeGel ||
      DosageForm.eyeOintment ||
      DosageForm.eyeSuspension ||
      DosageForm.ophthalmicUnspecified => ophthalmic,
      DosageForm.injection ||
      DosageForm.jointInjection ||
      DosageForm.intravenousInjection ||
      DosageForm.intramuscularInjection ||
      DosageForm.subcutaneousInjection => injection,
      DosageForm.inhaler || DosageForm.nebuliserSolution => inhalation,
      DosageForm.nasalSpray => nasal,
      DosageForm.suppository => rectal,
      null => null,
    };
    final route = switch (raw.trim().toUpperCase()) {
      'ORAL.SOLID' => oralSolid,
      'ORAL.LIQUID' => oralLiquid,
      'EFF' => effervescent,
      'TOPICAL' => topical,
      'EYE' || 'OPHTHALMIC' => ophthalmic,
      'INJECTION' => injection,
      'INHALATION' => inhalation,
      'NASAL' => nasal,
      'EAR' || 'OTIC' => otic,
      'RECTAL' => rectal,
      'VAGINAL' => vaginal,
      'MOUTH' => mouth,
      'SOAP' => soap,
      'SPRAY' when inferred == inhalation || inferred == nasal => inferred,
      'UNKNOWN' || '' => inferred,
      _ => null,
    };
    return inferred == null || route == inferred ? route : null;
  }
}
