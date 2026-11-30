# CalTrac

[![Tests](https://github.com/lermilio/caltrac/actions/workflows/tests.yml/badge.svg)](https://github.com/lermilio/caltrac/actions/workflows/tests.yml)

CalTrac is my personal Flutter app for tracking food, calories, macros, and
weight. It uses Firebase Authentication, Firestore, and Cloud Functions, with
OpenAI providing nutrition estimates from food descriptions.

This is an owner-only personal project. The configured and tested app platform
is iOS; the other platform folders do not currently have Firebase configuration.
WHOOP integration was part of the original app and is now manually paused.
Historical logs remain available.

[Watch the original demo](https://youtu.be/75LiN7F-GEs). The demo predates the
sign-in and reliability cleanup, and shows WHOOP while it was still active.

## What the app does

- Shows daily totals and weekly/monthly summaries for calories and macros.
- Estimates nutrition from food descriptions and shows it for confirmation before saving.
- Logs extra calories burned as a daily total, separate from food intake.
- Saves one weight entry per date and lets the owner view and delete entries.
- Restores the signed-in owner session and provides sign-out.

All logging forms retain the selected date after saving. While an operation is
pending, inputs and Add are disabled. Food logging distinguishes analysis,
confirmation, and saving. Failures retain input for retry; success messages
appear only after the save completes.

Dates must be real calendar days in `YYYY-MM-DD` format. Weights must be finite
numbers greater than zero. Extra calories must be whole numbers of zero or
more. Entering extra calories **replaces** that day's extra-calorie total; it
does not add another increment. Saving zero clears that total.

## Architecture

The app uses stateful Flutter screens and widgets, shared service functions,
and Firebase callables. It has not been converted to MVVM: some Firestore reads
and UI state still live in screens and widgets.

```mermaid
flowchart TD
    App[Flutter app] --> Auth[Firebase Auth and owner gate]
    Auth --> Screens[Summary and logging screens]
    Screens --> Functions[Owner-protected Cloud Functions]
    Screens --> Firestore[(Firestore with owner rules)]
    Functions --> Firestore
    Functions --> OpenAI[OpenAI nutrition estimates]
    Functions -. paused .-> WHOOP[WHOOP API]
```

| Location | Responsibility |
| --- | --- |
| `lib/main.dart` | Firebase initialization, authentication gate, and tab navigation |
| `lib/screens/` | Sign-in, daily/weekly/monthly summaries, food/extra-calorie forms, and weight form |
| `lib/widgets/` | Shared summary loading/refresh states, owner gate, and history widgets |
| `lib/services/` | Callable requests, nutrition response validation, input validation, and shared calculations |
| `functions/index.js` | Registers Firebase callables and applies owner authorization |
| `functions/*.js` | Food/weight persistence, nutrition parsing, validation, and paused WHOOP integration |
| `firestore.rules` | Restricts direct client access to the owner's log documents |
| `test/` | Flutter unit and widget regression tests |
| `functions/test/` | Backend tests and emulator-based Firestore rules tests |

### Logging and data flow

1. Food descriptions go through `NutritionParser` to the authenticated
   `parseNutrition` callable. The backend calls OpenAI using `gpt-4o-mini`,
   validates the response, and returns whole-number nutrition estimates.
2. The owner confirms the estimate. `addEntryLog` validates and saves it in a
   Firestore transaction. A stable meal ID prevents a retry from counting the
   same entry twice; distinct identical meals can still both be logged.
3. Weight entries go through `addWeightLog`, which validates the date and weight
   and transactionally rejects an existing entry for that date.
4. Extra-calorie saves and food deletions use client-side Firestore transactions
   under owner-only rules. They use the current document so other stored meals
   and totals are preserved.
5. Summaries read saved daily logs. When WHOOP is enabled, saved totals appear
   before an external refresh, with refresh status and retry feedback. In the
   current paused mode, summaries only read saved data.

The main document paths are:

```text
users/{legacyDataUid}/dailyLogs/{YYYY-MM-DD}
users/{legacyDataUid}/weightLogs/{YYYY-MM-DD}
users/{legacyDataUid}/integrations/whoop
```

Daily logs contain meals, intake/macros, and separate WHOOP and extra-calorie
values. Weight logs contain a timestamp and weight. The existing data-folder ID
differs from the Firebase Auth UID. `functions/owner_access.js` maps the verified
owner account to that legacy folder; changing the Auth UID must not rename or
redirect existing records.

### Authentication and external services

The Flutter owner gate waits for Firebase's session restoration before opening
data screens. Callable functions independently check the authenticated owner;
supplying a user ID in a payload does not grant access. Firestore rules allow
the owner to access daily and weight log documents and deny direct client
access to integration tokens. Server code uses the Admin SDK, so it performs
its own authorization checks.

The OpenAI key is a Firebase Secret Manager secret bound to `parseNutrition`.
The Flutter app does not load or bundle an OpenAI key or `.env` file. Provider
errors distinguish exhausted credits and quota limits from temporary rate
limits. Paid requests are not automatically retried.

WHOOP is paused by `whoopConnected` in `lib/services/whoop_connection.dart` and
`WHOOP_CONNECTED` in `functions/whoop_connection.js`, both currently `false`.
The server blocks WHOOP calls before accessing tokens, making requests, or
writing data. These switches are manual settings, not token-validity checks.
Reconnecting requires a valid WHOOP connection and enabling both switches.

With WHOOP paused, new dates only include saved or manually entered expenditure.
They do not represent an automatic measurement of total daily calories burned.
Pausing WHOOP does not revoke credentials or remove them from Git history.

## Run locally

The test workflow uses Flutter **3.32.1** (Dart **3.8.1**), Node.js **22**, and
Java **21** for the Firestore emulator. Running iOS also requires macOS, Xcode,
the iOS development tools, and CocoaPods.

From the project root:

```sh
flutter pub get
flutter devices
flutter run --debug
```

Start the iOS simulator before running, or select it in VS Code and use the
**CalTrac (Flutter debug)** launch profile. Launch `lib/main.dart` using Flutter;
running it with plain Dart does not provide Flutter's runtime.

Sign in with the existing owner's Firebase Authentication email/password.
The app has no public sign-up flow. Its checked-in Firebase configuration
identifies the project; authorization comes from sign-in, rules, and callable
owner checks.

**Normal app runs use the configured live Firebase project.** The test emulator
does not automatically redirect the running app. A fresh clone needs access to
the configured owner account and deployed backend to exercise the complete app.

## Tests and GitHub checks

[The Tests workflow](.github/workflows/tests.yml) runs on PRs targeting `main`,
pushes to `main`, and manual runs from GitHub's Actions tab. It produces three
checks:

| Check | What it verifies |
| --- | --- |
| Flutter tests | Sign-in/session behavior, logging feedback and retries, input validation, summaries, history, and transaction update behavior |
| Backend tests | Owner authorization, nutrition parsing/error handling, valid food/weight saves, duplicate prevention, and paused WHOOP behavior |
| Firestore rules | Owner access to logs, denial for other/signed-out accounts, and denial of client access to integration tokens |

The unit and widget tests substitute Firebase and provider dependencies.
Rules tests use the local Firestore emulator with the `demo-caltrac-security`
project, which has no live resources. The workflow needs no Firebase login,
OpenAI key, WHOOP credentials, or custom repository secrets. It does not deploy
anything. These checks do not replace testing the app on an iOS simulator or
device. Making passing checks mandatory for merges is a separate repository
setting.

Run the same test commands locally from the project root:

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub --concurrency=1 --reporter expanded

npm ci --prefix functions
npm test --prefix functions

# Requires Java 21. Starts/stops Firestore and supplies the emulator environment.
npx --yes firebase-tools@15.37.0 emulators:exec --project demo-caltrac-security --only firestore --non-interactive "npm --prefix functions run test:rules"
```

The rules test suite refuses to run without a localhost emulator endpoint.
The individual suites live under `test/` and `functions/test/`; the workflow
automates the tests that can also be run locally.

## Backend configuration and deployment

Merging a PR updates GitHub's source, not Firebase's running functions or rules.
Deployment is a separate, manual step. For backend development, install the
`functions/` dependencies and use Firebase CLI access to the intended project.

For a fresh backend setup, create the OpenAI secret interactively:

```sh
npx --yes firebase-tools@15.37.0 functions:secrets:set OPENAI_API_KEY --project caltrac-cd1a5
```

Enter its value at the prompt, never in source or a command argument. Deploy
`parseNutrition` when adding it or changing its secret binding. Deploy
`addEntryLog` and `addWeightLog` when changing their validation/save behavior;
deploy `fetchWhoopCalories` and `exchangeWhoopCode` when changing the server
WHOOP switch. Deploy `firestore.rules` separately when changing access rules.
Always target the intended functions or rules explicitly.

Paused WHOOP does not require credentials for deployment. If reconnecting,
configure `WHOOP_CLIENT_ID` and `WHOOP_CLIENT_SECRET` in runtime configuration
or an ignored local functions environment file. `functions/.env.example`
contains blank placeholders. Keep existing private configuration intact.

Environment files are ignored by Git. Removing a file or key from current
source does not erase past commits or revoke the old credential. Older app
builds that bundled an OpenAI key must be rebuilt to remove the asset; any
exposed credentials need separate revocation or rotation with their provider.

## Original demo screenshots

These show the original UI and may predate current status messages and sign-in.

### Summaries

<img src="https://github.com/user-attachments/assets/9cdfcf53-48ee-4ff1-bddf-1daf76e6a0d5" width="250"/>
<img src="https://github.com/user-attachments/assets/558b203c-278f-4cff-8e52-38b302dff62b" width="250"/>
<img src="https://github.com/user-attachments/assets/1edff3b0-7808-4a66-b387-c8d5caa1e829" width="250"/>

### Food logging

<img src="https://github.com/user-attachments/assets/7b955590-de83-4e22-b2e4-6b85fbf6a454" width="250"/>
<img src="https://github.com/user-attachments/assets/5db24ad7-8fa9-4881-a7b8-8059604741b0" width="250"/>
<img src="https://github.com/user-attachments/assets/5559a7fc-0a81-4c0d-9e6b-6171d011b38d" width="250"/>

### Weight logging

<img src="https://github.com/user-attachments/assets/4590c6e2-5540-4046-bde9-b61f676bd3d5" width="250"/>
<img src="https://github.com/user-attachments/assets/9efa3cfd-2a44-43c6-8da8-b5cadd82ec62" width="250"/>

### Summary updates

<img src="https://github.com/user-attachments/assets/bd6e6ccc-68d2-4fbe-9bd0-eeef5d4a5ef5" width="250"/>
<img src="https://github.com/user-attachments/assets/1108974c-23b2-458f-9914-673f43f5e89b" width="250"/>
