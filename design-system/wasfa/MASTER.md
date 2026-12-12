# Wasfa Design System — MASTER

> Global source of truth (Master + Overrides pattern from the ui-ux-pro-max
> skill). A page-specific file in `design-system/wasfa/pages/<page>.md`, if it
> exists, overrides this file for that page only.
>
> Stack: Flutter (Android only) · Locale `ar-EG` · RTL · Material 3.
> Brand: see `docs/brand-guidelines.md`.
> Color values are implemented in `lib/theme/wasfa_theme.dart`.

## Provenance
- Style direction: crisp, modern healthcare; bright teal with clean sky-blue accents, generous white surfaces, and restrained motion.
- UI priorities: readable Arabic/English, large text, reduced motion, visible focus, and color-not-only status cues.
- Flutter guideline taken from the skill: support large fonts with `MediaQuery.textScalerOf(context)`, never fixed font sizes.

## 1. Color tokens

All UI uses semantic tokens mapped per theme. No hex values inside screens.

| Token | Light | Dark | High contrast |
|---|---|---|---|
| background | #F7FAFC | #0B1220 | #FFFFFF |
| surface | #FFFFFF | #131D2E | #FFFFFF |
| text | #0F172A | #F1F5F9 | #000000 |
| textMuted | #64748B | #94A3B8 | #333333 |
| primary | #0D9488 | #2DD4BF | #00382E |
| onPrimary | #0F172A | #042F2E | #FFFFFF |
| primaryContainer | #E9F7F6 | #16263A | #D7EBE4 |
| onPrimaryContainer | #134E4A | #CCFBF1 | #00241D |
| accent | #0EA5E9 | #38BDF8 | #FFC107 |
| onAccent | #0F172A | #082F49 | #000000 |
| danger | #DC2626 | #F87171 | #8C0F0A |
| onDanger | #FFFFFF | #450A0A | #FFFFFF |
| dangerContainer | #FEECEC | #3B1C27 | #FFE3E0 |
| onDangerContainer | #991B1B | #FECACA | #5C0A06 |
| warningContainer | #FFF6E5 | #3B2E18 | #FFEFC2 |
| onWarningContainer | #854D0E | #FDE68A | #3A2800 |
| borderStrong | #64748B | #64748B | #000000 |
| focusRing | #0D9488 | #2DD4BF | #000000 |
| borderSoft (decorative only) | #E6EEF2 | #1E2D44 | #000000 |

Soft surfaces: teal `#E9F7F6`, sky `#EBF5FF`, amber `#FFF6E5`, coral `#FEECEC`.
Status pills: taken `#E6F9F0`/`#059669`, upcoming `#EBF5FF`/`#0284C7`,
review or missed `#FEECEC`/`#DC2626` (background/text).

Rules:
- `borderSoft` is decorative (dividers inside a card). It is **not** a control boundary; controls use `borderStrong`.
- Accent buttons use the configured `onAccent` label, with a clear outline where needed.
- Status = icon + word + color. Never color alone.
- Themes: light (default), dark, high-contrast (separate manual toggle in Settings).
- Cards use white/dark-slate surfaces, a subtle 4% black shadow in light mode, and a quiet 1dp border.

## 2. Typography

| Role | Font | Weight | Size (sp) | Line height |
|---|---|---|---|---|
| screenTitle | Readex Pro | 700 | 26 | 1.4 |
| drugName / cardTitle | Readex Pro | 600–700 | 20 | 1.4 |
| button | Readex Pro | 700 | 16 | 1.3 |
| body | Noto Sans Arabic | 500 | 15–16 | 1.5–1.6 |
| small (avoid for dose/warnings) | Noto Sans Arabic | 500 | 13 | 1.5 |

- Fonts are bundled as assets (offline): Readex Pro variable weight 160–700 for headings and Noto Sans Arabic variable weight 100–900 for body text (500 minimum). Both are SIL OFL 1.1; license copies are stored beside the font files in `assets/fonts/`.
- Text scale: derive from `MediaQuery.textScalerOf(context)`. Settings offer 3 steps (عادي / كبير / كبير جدًا). Layouts must not break up to ≈2.0× system scale (use `Wrap`, flexible heights, scrollable bodies; never fixed-height text containers).
- Numerals: Latin by default, Arabic-Indic optional.

## 3. Spacing, shape, sizes

- 8dp rhythm: 8 / 16 / 24 / 32 / 48. Screen horizontal padding 20dp.
- Minimum touch target **48dp** on Android (44pt on iOS). Primary actions are full width and at least 56dp high.
- Gap between adjacent tappable elements ≥ 16dp.
- Radius: cards 18–22, buttons 18, chips 16. Card border 1dp `borderSoft`; use a restrained shadow for surface separation.
- Icon base size 24–28dp (Material rounded/outlined family); icons are paired with labels where the action is not self-evident. Decorative icons next to a label are excluded from semantics.
- Bottom/top bars respect safe areas; scroll content gets bottom inset so nothing hides behind the nav bar or the camera FAB.

## 4. Core components

| Component | Spec |
|---|---|
| **BigButton (primary)** | At least 56dp, full width, `primary` fill, high-contrast `onPrimary` label + 24dp icon. Pressed: scale/ripple feedback without changing layout bounds. Disabled: reduced emphasis AND a visible reason line. |
| **BigButton (accent)** | As above with `accent` fill, `onAccent` label, 2dp `onAccent` border in light/HC. |
| **BigButton (danger)** | `danger` fill. Used only for destructive actions with a confirmation step. |
| **SpeakButton** "اسمعني" | Speaker icon + word. Fixed position (top-start of every drug/warning card). States: idle / speaking (shows "وقّف") / unavailable (explains why). |
| **MedCard** | Drug name (drugName style), dosage-form icon, dose line, timing line (قبل/بعد الأكل), SpeakButton. |
| **WarningCard** | `dangerContainer` + icon + severity word ("مهم جدًا" / "خلّي بالك") + plain sentence + next step ("كلّم الصيدلي"). Never color alone. |
| **ConfidenceBadge** | For extracted fields: "متأكدين" or "راجعه" (icon + word). Low-confidence fields get a 2dp warning outline. |
| **DoseTile** | Time, drug, state (جاية / اتاخدت ✓ / فاتت). State has icon + word. |
| **ConfirmBar** | Persistent confirmation with an "تراجع" (undo) action; no auto-dismissing toasts for anything important. |
| **Bottom nav** | Four labeled destinations: **الرئيسية**، **أدويتي**، **أسرتي**، **حسابي**. Active icon sits in a soft, illuminated primary circle. |

## 5. Logo

- Minimal geometric monogram: a rounded capsule crossed with a heart/shield of care.
- Rendered by `WasfaLogoMark` as clean rounded vector strokes; never use the old Arabic-letter badge.
- Pure white on the solid teal splash; primary teal on white or pastel surfaces.
- No gradients, 3D, or decorative effects.

## 6. Audio (core accessibility feature)

- Every MedCard and WarningCard has a SpeakButton.
- Setting "اقرا لي تلقائي": the screen summary is read on open.
- Controls: speed (بطيء / عادي), pause/stop, replay.
- Alarm screen speaks the drug name and dose aloud and uses a distinct alarm sound.
- Before relying on TTS: check that an Arabic voice is installed on first run; if not, explain and offer the Android voice-data install flow. If still unavailable, text stays fully usable (audio is an aid, never the only channel).
- Spoken text is the same text shown on screen (no divergent audio-only content).

## 7. Interaction & accessibility rules

- Every control has a `Semantics` label in Arabic; focus order = visual order (RTL).
- No swipe-only or drag-only actions; each has a button.
- Important results stay on screen; no timed toasts.
- Destructive actions (delete data, remove family member) need explicit confirmation with plain wording.
- Motion: 150–250ms, honor reduced motion (`MediaQuery.disableAnimations`), no looping animation except the camera/reading progress indicator.
- Dark mode and high contrast are tested independently (not inferred from light).
- Forms: visible labels above fields (not placeholder-only), inline errors with text + icon, large numeric keypad for phone numbers.

## 8. Anti-patterns (avoid)
Gradients, beige/olive surfaces, purple/pink AI-style palettes, complex shadows, 3D effects, color-only indicators, icon-only buttons, tiny "legal" text for medical warnings, auto-dismissing toasts, emoji as structural icons, placeholder-only fields, fixed-height text boxes.

## 9. MVP screens

In scope: splash and onboarding · four primary tabs (الرئيسية، أدويتي، أسرتي، حسابي) · prescription scan and review · local family contacts · account information · display settings.
Deferred: WhatsApp integration, medication reminders/alarm screen, export, and alternatives.

| # | Screen | Key rules |
|---|---|---|
| 1 | **Quick setup** (≤3 steps) | Voice-read. Steps: font size + voice test ("سامعني كويس؟") → meal times (فطار/غدا/عشا/نوم) → permissions with plain explanations (camera, notifications, exact alarms). Skipping a permission never blocks the app but states what will not work. Disclaimer shown once, in plain words, acknowledged by a big button. |
| 2 | **النهارده** | Top: next-dose card (drug, time, dose, SpeakButton). Below: today's DoseTiles. Camera FAB "صوّر الروشتة". Empty state: one sentence + one button. |
| 3 | **Scan** | Framing guide + spoken hints ("قرّب شوية"، "الإضاءة ضعيفة"). Flash toggle, pick-from-gallery fallback. Quality check before upload (blur / crop); retake offered, never a dead end. |
| 4 | **Review & confirm** | Prescription photo beside extracted drugs. ConfidenceBadge per field. Edit any field. Mandatory "تأكيد: دي أدويتي" before any reminder is created. No reminders from unconfirmed data. |
| 5 | **Drug details** | Name, active ingredient, what it is for, dose, before/after food, duration, warnings, interactions (WarningCard). SpeakButton per card. Facts come from the local drug database; if a drug is not in it, show "معلومات مش متوفرة، اسأل الصيدلي" instead of guessing. |
| 6 | **Reminder setup** | Times pre-filled from the prescription and the user's meal times; editable. |
| 7 | **Alarm screen** | Full screen, over lock screen. Drug name, dose, speaks aloud. Three buttons: "خدت الدوا" (primary) · "فكّرني بعد ١٠ دقايق" (accent) · "مش هاخده" (secondary). After the snooze limit the dose becomes "فاتت" and a persistent notification offers "ابلّغ أسرتي". |
| 8 | **أسرتي (simplified)** | Add 1–3 family contacts (name, phone, relation). Per contact: include drug name in the message? (toggle, default off). See family flow below. |
| 9 | **Settings** | Font size (3 steps), voice speed, auto-read, theme (light/dark/high contrast), permissions status, delete all my data, disclaimer, about. |

### Family flow (WhatsApp, user-initiated)
- When a dose is "فاتت", the app shows a big button **"ابعت لـ [الاسم] على واتساب"** (also available as a notification action).
- It opens WhatsApp with a **prefilled** message to the saved number; the patient (or whoever holds the phone) presses send. Nothing is sent automatically.
- Default message avoids the drug name: "جرعة الساعة ٨ لسه ما اتاخدتش." Including the drug name is an opt-in toggle per contact.
- If WhatsApp is not installed, fall back to the system share sheet / SMS composer.
- Limitation (accepted for MVP): if nobody presses the button, nobody is notified. Documented in the in-app family screen in plain words.

## 9. Pre-delivery checklist (UI)
- [ ] All colors from tokens; no hex in screens.
- [ ] Contrast script run after any token change (`python3 design-system/wasfa/tools/check_contrast.py`), 0 failures.
- [ ] Targets ≥56dp (primary actions 72dp), gaps ≥16dp.
- [ ] Layout verified at max text scale in light, dark and high-contrast.
- [ ] RTL verified: directional icons mirrored, order and alignment correct.
- [ ] Every card with medical content has a working SpeakButton; behavior verified when no Arabic voice is installed.
- [ ] Screen reader (TalkBack) pass over every MVP screen.
- [ ] No timed toasts for important info; undo available for confirmations.
- [ ] Reduced motion honored.
- [ ] Tested on a real device, including alarm behavior with battery optimization on.

## 10. Verification log
- `python3 design-system/wasfa/tools/check_contrast.py` → 63 PASS, 0 FAIL, exit 0 (light, dark, high-contrast).
- Verified: Readex Pro and Noto Sans Arabic weight ranges and SIL OFL 1.1
  licenses; both are bundled as offline assets.
- Not yet verified: TalkBack behavior, large-text layouts on device, and
  real-device rendering. The Flutter SDK is installed; device checks remain.
