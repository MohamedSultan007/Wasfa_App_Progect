# وصفة (Wasfa)

An Android-only Flutter prototype that helps people understand and organize
their medicines, with accessibility for older adults and people with low vision.

## Phase 2.5

The prototype now includes:

- A three-step onboarding flow with Arabic and English interfaces.
- A local demo sign-in, Google-demo, and guest flow. These are not connected to
  an identity provider and account data is held in memory only.
- Local family contact storage for names, Egyptian phone numbers, roles, and a
  primary caregiver.
- Prescription capture and a review-before-confirmation flow.
- Crisp teal light, deep-slate dark, and separate high-contrast themes, plus
  three text-size settings and four primary navigation tabs.
- A sample prescription for UI demonstrations and tests only.

The default Gemini Vision model is `gemini-4-hydrogen`. A live image-plus-JSON
request returned HTTP 200 on the configured key. The verified fallback order
is `gemini-3.8-flash`, `gemini-3.7-flash`, `gemini-3.6-flash`,
`gemini-3.5-flash`, then `gemini-3-flash-preview`; these also returned HTTP 200
and are tried after 429, 404, or 503 responses. The app preserves candidate
readings and labels uncertain results for pharmacist review; it does not
replace professional medical advice.

The Gemini key is read from the compile-time `GEMINI_API_KEY` define. For a
local demo, load it from `.env` in your shell without printing it, then pass it
to `flutter run` as a Dart define:

```sh
set -a
. ./.env
set +a
flutter run --dart-define=GEMINI_API_KEY="$GEMINI_API_KEY" \
  --dart-define=GEMINI_MODEL=gemini-4-hydrogen
```

A client-side key can be extracted from a distributed app; use a trusted
backend before any public release.

  ## Phase 4

  - Medication schedules are parsed into editable local reminder times and
    scheduled as Android notifications, with a five-second test notification,
    snooze/taken actions, and inexact-alarm fallback.
  - Today's view tracks individual doses, recent adherence, and optional course
    progress without changing the saved prescription format.
  - Family follow-up supports a primary caregiver, WhatsApp medication summaries,
    overdue-dose check-ins, and a local quick-care card.
  - Reminder, adherence, family, and care-profile data remain on-device. WhatsApp,
    calling, and sharing open the corresponding Android app when available.

  ## Design references

- Brand guidance: [`docs/brand-guidelines.md`](docs/brand-guidelines.md)
- Flutter design system: [`design-system/wasfa/MASTER.md`](design-system/wasfa/MASTER.md)
- Contrast checker: `python3 design-system/wasfa/tools/check_contrast.py`

## Development

Flutter and Dart are needed to work on this project. Check the installed
versions with `flutter --version` and `dart --version`. Run `flutter analyze`
and `flutter test` before trying the app on a device. No APK should be built or
committed without approval.
