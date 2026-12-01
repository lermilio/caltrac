# Architecture and development

[Back to the project overview](../README.md)

This guide documents the implementation, local setup, tests, and backend
configuration for CalTrac. It is a reference for working on this personal app;
the main README provides the feature overview and demo.

## Architecture

The app uses stateful Flutter screens and widgets, shared service functions,
and Firebase callables. Screens and widgets manage UI state and some Firestore
reads; shared services and backend modules handle reusable operations.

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

## Logging behavior

All logging forms retain the selected date after saving. While an operation is
pending, inputs and Add are disabled. Food logging distinguishes analysis,
confirmation, and saving. Failures retain input for retry; success messages
appear only after the save completes.

Dates must be real calendar days in `YYYY-MM-DD` format. Weights must be finite
numbers greater than zero. Extra calories must be whole numbers of zero or
more. Entering extra calories **replaces** that day's extra-calorie total; it
does not add another increment. Saving zero clears that total.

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

[The Tests workflow](../.github/workflows/tests.yml) runs on PRs targeting `main`,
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
