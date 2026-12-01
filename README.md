# CalTrac

[![Tests](https://github.com/lermilio/caltrac/actions/workflows/tests.yml/badge.svg)](https://github.com/lermilio/caltrac/actions/workflows/tests.yml)

CalTrac is a personal fitness and nutrition tracker built with **Flutter and
Firebase**. I built it to bring food intake, calories burned, and weight history
into one place, making it easier to understand how eating and activity relate
to progress over time.

The app combines **food logging and AI nutrition estimates** with **calorie data
from my WHOOP fitness band**. The WHOOP integration is configured for my own
account, giving me a way to compare what I eat with my band's recorded calorie
expenditure across days, weeks, and months.

[Watch the demo](https://youtu.be/75LiN7F-GEs)

## 📱 Progress tabs and WHOOP integration

- **Daily, weekly, and monthly summaries** show calories consumed, calories
  burned, net calories, and macros.
- **WHOOP integration** pulls calorie expenditure from my fitness band through
  the WHOOP API and combines it with manually logged food and extra activity
  calories.
- **Date navigation** makes it easy to look back at previous days, weeks, and
  months and compare intake with recorded expenditure.

<img src="https://github.com/user-attachments/assets/9cdfcf53-48ee-4ff1-bddf-1daf76e6a0d5" width="250"/>
<img src="https://github.com/user-attachments/assets/558b203c-278f-4cff-8e52-38b302dff62b" width="250"/>
<img src="https://github.com/user-attachments/assets/1edff3b0-7808-4a66-b387-c8d5caa1e829" width="250"/>

## 🍽️ Food and calorie logging

- Describe a meal in plain language, such as **"chicken breast, 8 oz, raw"** or
  **"a burrito with rice, steak, cheese, and guacamole."**
- OpenAI estimates the total **calories, protein, carbs, and fat**. Review and
  confirm the estimate before it is saved.
- View and delete food entries for a selected date.
- Enter extra calories burned to account for activity beyond the band's
  recorded value. This sets the extra-calorie total for that day.

<img src="https://github.com/user-attachments/assets/7b955590-de83-4e22-b2e4-6b85fbf6a454" width="250"/>
<img src="https://github.com/user-attachments/assets/5db24ad7-8fa9-4881-a7b8-8059604741b0" width="250"/>
<img src="https://github.com/user-attachments/assets/5559a7fc-0a81-4c0d-9e6b-6171d011b38d" width="250"/>

## ⚖️ Weight tracking

Log weight by date, view previous entries, and delete entries when needed.
Keeping weight history alongside food and activity summaries helps put daily
numbers in the context of longer-term progress.

<img src="https://github.com/user-attachments/assets/4590c6e2-5540-4046-bde9-b61f676bd3d5" width="250"/>
<img src="https://github.com/user-attachments/assets/9efa3cfd-2a44-43c6-8da8-b5cadd82ec62" width="250"/>

## How it works

1. **Flutter** provides the logging forms, history, and progress screens.
2. **Firebase Cloud Functions** handle nutrition requests to OpenAI and the
   account-specific WHOOP integration. API credentials stay on the backend.
3. **Firestore** stores daily meals, nutrition totals, recorded expenditure,
   and weight entries. The summary screens read those records and aggregate
   them for the selected period.
4. **Firebase Authentication and owner access checks** protect this personal
   account's data in the app, callable functions, and database rules.

A recent cleanup added input validation, clearer loading/error feedback, and
Firestore transactions with stable meal IDs to make saves and retries more
reliable. **GitHub Actions runs Flutter, backend, and Firestore rules tests on
pull requests.**

### Seeing the logs and summaries together

<img src="https://github.com/user-attachments/assets/bd6e6ccc-68d2-4fbe-9bd0-eeef5d4a5ef5" width="250"/>
<img src="https://github.com/user-attachments/assets/1108974c-23b2-458f-9914-673f43f5e89b" width="250"/>

## Current status

This is a personal iOS app connected to my accounts. I intentionally paused
WHOOP syncing after I stopped using the band. Historical WHOOP data is still
available, and food, extra-calorie, and weight logging remain active. The demo
and screenshots show the original integration in use.

## Technical details

See the [architecture and development guide](docs/DEVELOPMENT.md) for the
architecture diagram, main files, data flow, document paths, authentication,
external services, local setup, tests, and deployment notes.
