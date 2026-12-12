# Brand Guidelines v1.0 — وصفة (Wasfa)

> Source of truth for the brand. Colors here must match
> `design-system/wasfa/MASTER.md` and `lib/theme/wasfa_theme.dart`.

## Quick Reference
- **Primary Color:** #0D9488 (فيروزي طبي حيوي)
- **Secondary Color:** #0EA5E9 (سماوي صافي)
- **Primary Font:** Readex Pro (headings) + Noto Sans Arabic (body)
- **Voice:** صبور، دافي، بسيط
- **Tagline:** وصفة… تفهّم حضرتك دواك

## 0. Brand idea
"وصفة" معناها الروشتة ومعناها كمان وصفة الأكل. الهوية بتجمع المعنيين: ورقة
روشتة دافية، حبر واضح، ولمسة مطبخ بيتي. الإحساس: حفيد صبور أو صيدلي جار
بيشرح بهدوء. مش مستشفى ومش روبوت.

Audience: كبار السن وأسرهم، ضعاف البصر، وغير القادرين على القراءة.

## 1. Color Palette

### Primary Colors
| Name | Hex | RGB | Usage |
|------|-----|-----|-------|
| فيروزي طبي (Wasfa Teal) | #0D9488 | rgb(13,148,136) | Primary buttons, links, active states, logo |
| سماوي (Clear Sky) | #0EA5E9 | rgb(14,165,233) | Secondary actions, links and interactive details |

### Secondary / Status Colors
| Name | Hex | RGB | Usage |
|------|-----|-----|-------|
| أحمر (Alert Red) | #DC2626 | rgb(220,38,38) | Danger, missed dose and destructive actions |
| فيروزي ناعم | #E9F7F6 | rgb(233,247,246) | Service cards and confirmation surfaces |
| سماوي ناعم | #EBF5FF | rgb(235,245,255) | Upcoming/review and interactive surfaces |
| عنبر ناعم | #FFF6E5 | rgb(255,246,229) | Gentle cautions |
| أحمر مرجاني ناعم | #FEECEC | rgb(254,236,236) | Warnings and sign-out surfaces |
| تم التناول | #E6F9F0 / #059669 | — | Taken status background / label |
| قادم | #EBF5FF / #0284C7 | — | Upcoming status background / label |
| يحتاج مراجعة | #FEECEC / #DC2626 | — | Review/missed status background / label |

### Neutral Palette
| Name | Hex | RGB | Usage |
|------|-----|-----|-------|
| خلفية ثلجية | #F7FAFC | rgb(247,250,252) | Default light page background |
| أبيض صافي | #FFFFFF | rgb(255,255,255) | Cards and controls |
| كحلي الحبر | #0F172A | rgb(15,23,42) | Primary text |
| رمادي مزرق | #64748B | rgb(100,116,139) | Secondary text |
| حد ناعم | #E6EEF2 | rgb(230,238,242) | Quiet card borders and dividers |
| خلفية ليلية | #0B1220 | rgb(11,18,32) | Deep slate dark background |
| سطح ليلي | #131D2E | rgb(19,29,46) | Dark cards |
| فيروزي ليلي | #2DD4BF | rgb(45,212,191) | Dark theme primary |
| سماوي ليلي | #38BDF8 | rgb(56,189,248) | Dark theme accent |

High-contrast remains a separate opt-in setting. Dark-mode semantic tokens are
documented in `design-system/wasfa/MASTER.md`.

### Rules
- No gradients, beige backgrounds, muted olive, or purple/pink AI-style palettes.
- Color is never the only signal: every status has an icon + a word.
- Use dark ink on the bright teal primary fill for readable action labels.
  The geometric mark may use white on teal; status pills pair icon, word and
  their specified color tokens.

## 2. Typography

### Font Stack
```
heading: 'Readex Pro'        (Arabic-capable, Lexend-based, readability-first)
body:    'Noto Sans Arabic'  (weight 500 minimum)
```
Both are bundled as app assets (offline). Verified variable-font ranges:
Readex Pro weights 160–700 and Noto Sans Arabic weights 100–900. Both are
distributed under SIL OFL 1.1; license copies are kept beside the font assets
in `assets/fonts/`.

### Type Scale (sp, scales with system font size)
| Element | Font | Weight | Size | Line Height |
|---------|------|--------|------|-------------|
| Screen title | Readex Pro | 700 | 26 | 1.4 |
| Drug name / card title | Readex Pro | 600–700 | 20 | 1.4 |
| Body | Noto Sans Arabic | 500 | 15–16 | 1.5–1.6 |
| Button label | Readex Pro | 700 | 16 | 1.3 |
| Small (avoid for dose or warnings) | Noto Sans Arabic | 500 | 13 | 1.5 |

Numerals: Latin (0123) by default, matching Egyptian drug packaging;
Arabic-Indic (٠١٢٣) as a setting.

## 3. Logo

**Concept:** a minimal geometric monogram combining a rounded capsule and an
overlapping heart/shield of care. The mark is drawn with calm, rounded strokes
and does not rely on an Arabic letterform.

### Variants
- **Primary:** mark + "وصفة" wordmark (horizontal).
- **Icon:** mark only (app icon, notification icon).
- **Monochrome:** single color, for the Android notification icon (must be a flat white silhouette).

### Clear space / size
- Clear space = width of the capsule stroke on all sides.
- Minimum size: 48dp for the mark; 96dp wide for the full logo.

### Don'ts
- No gradients, shadows or 3D.
- Don't rotate, stretch, or recolor outside the palette.
- Don't put the mark on busy photos (use paper or primary backgrounds).

The Flutter mark is painted as vector geometry in `WasfaLogoMark`; use it in
white on the pure teal splash and in teal on white or pastel surfaces.

## 4. Voice & Tone

### Brand Personality
- **صبور (Patient):** بنشرح مرة وأتنين وتلاتة من غير ما نزهق.
- **دافي (Warm):** زي حد من العيلة، مش مؤسسة.
- **بسيط (Plain):** عامية مصرية، جمل قصيرة، من غير مصطلحات.
- **صادق (Honest):** لو مش متأكدين، بنقول وبنقول يسأل مين.

### Voice Chart
| Trait | We Are | We Are Not |
|-------|--------|------------|
| صبور | "ولا يهمك، هنقراها تاني" | "فشل في القراءة" |
| بسيط | "قرص واحد الصبح بعد الفطار" | "يُؤخذ q.d. p.c." |
| صادق | "مش لاقيين الدوا ده عندنا، اسأل الصيدلي" | (تخمين معلومة) |

### Tone by Context
| Context | Tone | Example |
|---------|------|---------|
| Reminder | لطيف ومباشر | "حضرتك خدت دوا الضغط؟" |
| Success | مطمئن، من غير احتفال زيادة | "تمام، سجّلنا إنك خدته." |
| Interaction warning | هادي وواضح، ويقول يعمل إيه | "الدوايين دول مينفعش مع بعض. كلّم الصيدلي قبل ما تاخدهم." |
| Read error | معتذر، ويدّي خطوة تالية | "الصورة مش واضحة. جرّب في ضوء أكتر." |
| Missed dose | من غير لوم | "جرعة الساعة ٨ لسه متاخدتش. تحب نبلّغ [الاسم]؟" |

### Prohibited
- مصطلحات طبية من غير شرح.
- لغة تخويف ("خطر شديد!!") أو لوم ("إنت نسيت").
- وعود طبية ("هيشفيك"). التطبيق مساعد مش بديل للدكتور.

## 5. Imagery & Icons
- Illustration: flat, paper-cut feel, brand palette only. No stock photos of smiling models.
- Icons: **Phosphor**, one style (regular outline, 2dp stroke), 28dp base size, always with a text label.
- Drug imagery: simple generic pill/capsule/syrup/injection shapes by dosage form, not brand packaging.
- No emojis as structural icons.
