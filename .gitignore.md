# Buxel


## Calendar and date handling

- English uses the Gregorian calendar and the standard Flutter date picker.
- Persian uses the Jalali (Solar Hijri) calendar, including the Persian date picker, Persian month names, and Jalali day/year display.
- Dashboard totals, transaction filters, annual summaries, and charts are grouped by the active calendar.
- Transaction dates remain persisted as Gregorian ISO-8601 `DateTime` values. Switching language therefore changes presentation and grouping without rewriting stored transaction dates.

**Buxel** is a personal budget planner based on the structure and calculation rules in `reference/Unlimited_Budget_Planner.xlsx`. It is built with Flutter so the same application can be packaged for Windows and Android.

## What's implemented

- **Overview:** monthly income, expenses, savings, savings rate, a selectable 12-month budget table, and recent transactions.
- **Transactions:** create, edit, delete, search, and filter income and expense entries by month and year.
- **Charts:** savings percentage by month and grouped income / expenses / savings charts for all 12 months.
- **Settings:** English/Persian language selection (Gregorian/Jalali calendar follows the selected language), currency symbol/code display, and system, light, or dark appearance.
- **Persian UI and calendar:** choose `Settings → Language → فارسی` to switch immediately; the selection is saved on the device. Buxel translates its interface, switches to right-to-left layout, uses the Jalali (Solar Hijri) calendar for displayed dates, the Persian date picker, monthly filters, annual summaries, and charts, and accepts Persian and Arabic-Indic digits in amount input.
- **Persistence:** transaction data and preferences are stored locally on the device using `shared_preferences`. Transaction dates remain stored as Gregorian ISO-8601 values so switching language/calendar does not rewrite existing data.
- **Branding:** Windows uses the supplied `Buxel_Icon_02_Wallet.ico`; Android launcher icons are generated from the same artwork.

## Workbook logic retained

The original workbook has three sheets:

| Workbook sheet | Buxel feature |
|---|---|
| `Monthly Budget` | Monthly totals and savings calculations |
| `Details` | Transaction ledger: Date, Category, Description, Amount, Type |
| `Savings Graphs` | Savings percentage and income / expenses / savings visualizations |

The calculations are preserved as:

- `Savings = Income - Expenses`
- `Savings % = 0` when income is zero; otherwise `Savings / Income × 100`

The workbook currently contains the month rows January–March and no saved transaction rows. Buxel therefore starts with an empty ledger and displays all 12 months; it does not invent or import transactions. The workbook did not specify a currency, so the currency field is user-configurable and starts blank.

## Build status

The Flutter source, platform-generation scripts, app branding, tests, and CI workflow are included. The app persists the selected language on each device; existing transactions and settings are preserved when switching between English and Persian. Compiled `.exe` and `.apk` binaries are not included in this source bundle because this workspace does not have the Flutter SDK, Android SDK, or Windows desktop compiler installed. Build them locally with the scripts below or through GitHub Actions.

## Run during development

Install Flutter (stable), then from this folder:

```powershell
flutter create --project-name buxel --org com.buxel --platforms=android,windows .
.\tool\patch_platforms.ps1
Copy-Item assets/branding/Buxel_Icon_02_Wallet.ico windows/runner/resources/app_icon.ico -Force
flutter pub get
dart run flutter_launcher_icons
flutter run -d windows
```

For Android, connect an Android device with USB debugging enabled or start an emulator, then run:

```powershell
flutter run -d android
```

## Build the Windows app and Android APK

The Windows desktop build requires Flutter plus **Visual Studio 2022 with the Desktop development with C++ workload**. The Android build requires Android Studio / Android SDK and accepted Android SDK licenses.

Run either build from PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\build_windows.ps1
powershell -ExecutionPolicy Bypass -File .\tool\build_android.ps1
```

Or build both:

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\build_all.ps1
```

Build outputs are placed in `dist/`:

- `Buxel-Windows-x64.zip` — contains `Buxel.exe` and the Flutter runtime files required beside it. Extract the full folder before running the EXE.
- `Buxel-Android.apk` — install on an Android device. The default local build is for testing/sideloading; prepare a private release keystore before publishing through Google Play.

## Build through GitHub Actions

The workflow at `.github/workflows/build.yml` builds Windows and Android artifacts on their supported GitHub-hosted runners. Push the project to a GitHub repository on `main` or `master`, or start **Build Buxel** from the repository's Actions tab using `workflow_dispatch`. Download the `Buxel-Windows-x64` and `Buxel-Android-APK` workflow artifacts when the run completes.

## Data and privacy notes

This version keeps budget data on the device in the platform preferences store; Buxel does not encrypt that local store. It does not have account login, cloud synchronization, automatic backup, bank connections, or currency conversion. Clearing app data or uninstalling the app may remove locally stored transactions; add an export/backup feature before relying on Buxel as the only copy of important financial records.

## Project layout

```text
Buxel/
├── .github/workflows/build.yml
├── assets/branding/
│   ├── Buxel_Icon_02_Wallet.ico
│   ├── buxel_android.png
├── lib/main.dart
├── lib/calendar/buxel_calendar.dart
├── lib/l10n/app_strings.dart
├── reference/Unlimited_Budget_Planner.xlsx
├── test/buxel_logic_test.dart
├── tool/
│   ├── build_all.ps1
│   ├── build_android.ps1
│   ├── build_windows.ps1
│   ├── patch_platforms.py
│   ├── patch_platforms.ps1
│   └── prepare.ps1
└── pubspec.yaml
```

## License

Private project. Add a license before distributing the source publicly.
