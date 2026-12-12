# Wasfa (وصفة)

Wasfa is a Flutter mobile application built to help patients and caregivers read medical prescriptions, manage daily medication schedules, and keep track of dose adherence. It is designed with Arabic and English support and includes a local dataset of Egyptian market medications.

## What the app does

- **Prescription scanning and review:** Capture a prescription photo and extract medicine names, dosages, and instructions using Gemini. Before saving, you can edit any extracted item, check dosage forms, and adjust reminder times.
- **Egyptian drug lookup and safety checks:** Matches extracted medicines against a bundled Egyptian drug index (`assets/data/egyptian_drugs.csv.gz` and `egypt_medicines_db.json`) alongside OpenFDA data, and flags potential drug-to-drug interactions.
- **Reminders and adherence tracking:** Schedule daily doses with a custom scroll-wheel time picker, mark doses as taken or missed, and review a 7-day adherence summary in the dedicated Adherence tab.
- **Voice read-aloud:** Reads medicine details and instructions aloud using Gemini TTS with local disk caching, falling back automatically to on-device speech (`flutter_tts`) when offline or rate-limited.
- **Family caregiver alerts:** Add family contacts and configure missed-dose escalation via WhatsApp.
- **Accounts and offline sync:** Supports guest mode as well as Firebase Authentication and Firestore sync with an offline outbox.
- **Localization and theming:** Full Arabic (RTL) and English (LTR) support with light and dark modes built around the Readex Pro typeface.

## Project structure

```text
lib/
  app/          # App strings, localization, settings, and display helpers
  core/
    ai/         # Gemini prescription parsing and models
    medicines/  # Egyptian drug index, grounding, OpenFDA, and interaction checks
    storage/    # Local key-value store, account store, and Firestore sync
    utils/      # Bidi text and time formatting helpers
    voice/      # Gemini TTS service, audio caching, and local speech fallback
  features/
    auth/       # Login, guest mode, and Firebase auth backend
    family/     # Caregiver contacts, overdue monitor, and WhatsApp escalation
    medicines/  # Medicine storage and details bottom sheet
    prescription/ # Prescription review and edit flow
    reminders/  # Dose scheduling, notifications, and wheel time picker
    scan/       # Camera and gallery capture screen
  screens/
    home/       # Split home modules (adherence tab, dialogs, reusable cards)
    home_screen.dart
    settings_screen.dart
    splash_screen.dart
    welcome_screen.dart
  theme/        # Color palette and light/dark ThemeData
  widgets/      # Shared UI components
test/           # Unit and widget test suite (134 tests)
```

## Requirements

- Flutter SDK (Dart 3.x)
- JDK 21 (required for Android release builds and Android Lint)
- Android SDK / connected device or emulator

## Environment setup

API keys are loaded at build/run time via `--dart-define-from-file=.env`. The `.env` file is ignored by Git.

1. Copy the example environment file:

```bash
cp .env.example .env
```

2. Fill in your keys inside `.env` (Gemini API key and any optional WhatsApp/Firebase configuration).
3. Make sure `android/app/google-services.json` is configured for your Firebase project if you are using cloud authentication and sync.

## Running the project

Install dependencies:

```bash
flutter pub get
```

Run in debug or profile mode:

```bash
flutter run --dart-define-from-file=.env
```

## Testing and analysis

Run static analysis:

```bash
flutter analyze
```

Run the test suite:

```bash
flutter test
```

## Building the release APK

To build a universal Android release APK:

```bash
JAVA_HOME=/usr/lib/jvm/java-21-openjdk flutter build apk --release --dart-define-from-file=.env
```

The output file will be generated at:

```text
build/app/outputs/flutter-apk/app-release.apk
```

## Disclaimer

Wasfa is an assistive tool for organizing prescriptions and medication reminders. It does not replace a licensed physician or pharmacist. Always verify extracted prescription details, dosages, and drug interactions with a healthcare professional.