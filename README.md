# Caltrac

- CalTrac is a personal fitness and nutrition tracker built in **Flutter** with a **Firebase backend**.  
- It combines **manual food/drink logging** with **automated WHOOP API data** to help users track calories, macros, and weight over time.  
- This project demonstrates skills in **mobile app development, API integration, and backend architecture**.
- Check out a short demo video: https://youtu.be/75LiN7F-GEs 

## Local Firebase configuration

Food estimates use the owner-protected `parseNutrition` Firebase callable. The
Flutter app sends only a food description; OpenAI requests, the existing prompt
and model, and provider-response validation run on the server. The app no longer
loads or bundles a `.env` file or OpenAI key.

Configure `OPENAI_API_KEY` using Firebase Secret Manager. From the project root,
run `firebase functions:secrets:set OPENAI_API_KEY --project caltrac-cd1a5` and enter
the value at the prompt; keep it out of commands, source, and screenshots. The
secret is bound only to `parseNutrition`. Publish that callable before running
the updated app:

```sh
firebase deploy --project caltrac-cd1a5 --only functions:parseNutrition
```

Existing installed app builds may still contain the previously bundled key;
rebuild the updated app to remove the asset. If a build containing the key was
shared outside trusted devices, rotate that key separately.

An OpenAI HTTP 429 can indicate rate limiting or billing/usage limits. The
backend distinguishes exhausted credits and quota errors from temporary rate
limits, returns safe messages, and does not automatically retry paid requests.
For `credit_balance_exhausted`, add API credits in OpenAI's billing settings;
retries alone cannot restore access. Food input is retained after failures.

WHOOP sync is manually paused. The app's `whoopConnected` switch in
`lib/services/whoop_connection.dart` and the server's `WHOOP_CONNECTED` switch in
`functions/whoop_connection.js` are both `false`. Summaries read existing totals;
they do not fetch new expenditure from WHOOP. Historical records are preserved.
Recorded expenditure on new dates is limited to any saved or manually entered
values; it is not an automatic measurement of total calories burned.

The app switch controls requests and status text. The server switch blocks both
WHOOP callables before token reads, external requests, or writes, including calls
from older app versions. It takes effect on the server only after deployment.
These switches do not check token validity or revoke credentials. Reconnecting
requires a valid WHOOP connection and enabling both switches; setting the app
switch alone does not reconnect WHOOP.
WHOOP credential parameters are declared only while connected so unrelated
functions can deploy without WHOOP credentials. Configure valid values before
re-enabling it.

The functions read `WHOOP_CLIENT_ID` and `WHOOP_CLIENT_SECRET` from runtime
configuration or a local environment file. For a fresh checkout, copy
`functions/.env.example` to `functions/.env.caltrac-cd1a5` and fill in the values
locally. Keep an existing local configuration file intact. Environment files are
ignored by Git; the example contains variable names with blank values.

Removing an environment file from Git tracking does not remove it from past
commits or revoke an exposed credential. Revoke or rotate any exposed WHOOP
secret separately with the provider before treating that exposure as resolved.

Merging a PR does not publish Firebase changes. The owner checks in the functions
and the Firestore rules take effect in the live project only after deployment.
Running the app normally uses the live Firebase project; configuring emulator
tests does not redirect the app to those emulators.


## 🛠️ Tech Stack
- **Flutter** – cross-platform mobile development  
- **Firebase** – Firestore Database, backend functions  
- **WHOOP API** – pulls daily calories burned + workout data  
- **OpenAI API** – estimates nutrition through an owner-protected Firebase function
- **GitHub** – version control, CI/CD ready  


##  📱 Progress Tabs

- Users can view Daily, Weekly, and Monthly summaries.
- WHOOP is currently disconnected; summaries display saved totals without external refreshes.
- Ability to navigate to previous days, weeks, and months. Days with no data will display an adequate message. 


<img src="https://github.com/user-attachments/assets/9cdfcf53-48ee-4ff1-bddf-1daf76e6a0d5" width="250"/>
<img src="https://github.com/user-attachments/assets/558b203c-278f-4cff-8e52-38b302dff62b" width="250"/>
<img src="https://github.com/user-attachments/assets/1edff3b0-7808-4a66-b387-c8d5caa1e829" width="250"/>


## 🍽️ Calorie Logging

- Choose between logging calories consumed or extra calories burned (to account for inaccurate whoop readings).
- Entering Calories Consumed: Enter input (item or raw data), along with date -> AI parses natural language input -> Extracts Calories, Protein, Carbs, and Fats -> User confirms data, summary data updates.
- Examples: “10 oz ground beef 93 percent lean” | “Burrito from chipotle with white rice, steak, cheese and guacamole” | “100 cals, 10g protein, 5g carbs, 3g fat".
- Ability to view and delete entries for a specified date.


<img src="https://github.com/user-attachments/assets/7b955590-de83-4e22-b2e4-6b85fbf6a454" width="250"/>
<img src="https://github.com/user-attachments/assets/5db24ad7-8fa9-4881-a7b8-8059604741b0" width="250"/>
<img src="https://github.com/user-attachments/assets/5559a7fc-0a81-4c0d-9e6b-6171d011b38d" width="250"/>


## ⚖️ Weight Logging

- Enter weight and date, click add.
- Ability to view and delete entries at will.

## Logging validation and tests

Log dates must be real calendar dates in `YYYY-MM-DD` format. Weights must be
finite numbers greater than zero. Extra calories must be whole numbers of zero
or more; saving zero clears the extra-calorie total for that day. An extra-calorie
save replaces that day's extra-calorie value rather than adding to it, and uses
a Firestore transaction to preserve existing meals and WHOOP totals.

All logging forms retain the selected date after saving, block repeated taps
while busy, and preserve input after failures. Food logging shows separate
analysis, confirmation, and saving stages. Backend food and weight saves also
validate incoming dates and values. The stricter backend validation takes effect
after deploying `addEntryLog` and `addWeightLog`; merging alone does not deploy it.

Run Flutter regression tests from the project root with `flutter test`. Tests
live under `test/` and use local substitutes for Firebase and nutrition requests.
Run backend tests with `npm test` from `functions/`; they live under
`functions/test/`. These tests do not write to the live database or call OpenAI.
Firestore authorization tests are separate: `npm run test:rules` requires the
Firestore emulator.


<img src="https://github.com/user-attachments/assets/4590c6e2-5540-4046-bde9-b61f676bd3d5" width="250"/>
<img src="https://github.com/user-attachments/assets/9efa3cfd-2a44-43c6-8da8-b5cadd82ec62" width="250"/>

## Summaries Updating for Logs

- Demo of flow: User entering calories in and out, and summaries getting updated in real time.


<img src="https://github.com/user-attachments/assets/bd6e6ccc-68d2-4fbe-9bd0-eeef5d4a5ef5" width="250"/>
<img src="https://github.com/user-attachments/assets/1108974c-23b2-458f-9914-673f43f5e89b" width="250"/>



