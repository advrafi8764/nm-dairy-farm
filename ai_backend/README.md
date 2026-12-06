# NM Farm Management — AI Analysis Backend

This is a server-side proxy for the app's future ChatGPT analysis feature. **Never put OPENAI_API_KEY in the Android app, GitHub source, or a public file.**

## Required environment variables

- `OPENAI_API_KEY`: secret key created in the OpenAI API platform; API billing is separate from ChatGPT subscriptions.
- `APP_ACCESS_TOKEN`: a long random secret shared only with the app/backend configuration.
- `OPENAI_MODEL`: optional model override (default: `gpt-4.1-mini`).
- `PORT`: optional server port.

## Run

1. Use a Node.js 20+ host with HTTPS.
2. In the host's secret/environment settings, set the variables above. Do not commit a real .env file.
3. Install dependencies with `npm install`, then start with `npm start`.
4. Check `GET /health`.
5. Send authenticated JSON to `POST /api/farm-analysis`:

```json
{
  "reportType": "daily",
  "farmSummary": {
    "animals": [],
    "weightRecords": [],
    "milkRecords": [],
    "feedRecords": [],
    "healthRecords": [],
    "financeRecords": []
  }
}
```

Allowed report types: `daily`, `weekly`, `question`, `alert`. For `question`, include a `question` string.

Headers: `Authorization: Bearer <APP_ACCESS_TOKEN>` and `Content-Type: application/json`.

## Current implementation status

- Secure server-side OpenAI proxy scaffold: included.
- Request validation, rate limiting, Bengali analysis instructions, and health-safety boundaries: included.
- Android app screen, local offline queue, scheduled reports, threshold alerts, and end-to-end connection: **not yet implemented or tested**.
- Hosting, HTTPS URL, and secrets must be configured before the app can call this service.
- Daily/weekly scheduling must be configured after hosting; Android periodic background work is not guaranteed to run at an exact clock time.

AI output is advisory only, not veterinary diagnosis or treatment.
