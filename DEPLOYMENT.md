# Separate backend and frontend deployment

This repository keeps the TanStack frontend at the repository root and runs the email webhook/queue API as an independent Node service in `backend/`.

## Local development

Frontend, from the repository root:

```sh
npm install
Copy-Item .env.example .env
npm run dev
```

Backend, in another terminal:

```sh
cd backend
npm install
Copy-Item .env.example .env
npm run dev
```

Fill `.env` with the Supabase URL and publishable key, the `VITE_FIREBASE_*` values from your Firebase web app config, and `VITE_BACKEND_URL=http://localhost:8081`. Enable Google, Email/Password, and Phone under Firebase Authentication > Sign-in method. Fill `backend/.env` with the Supabase URL, Supabase service-role key, Supabase legacy JWT secret, Firebase Admin service-account JSON, allowed frontend origins, and Lovable API key. Keep secrets out of Git.

The backend health check is `http://localhost:8081/health`. The frontend checks this endpoint and shows its animated store-opening screen until the backend reports healthy.

## Fly.io backend

Apply the Supabase migrations from the repository before using the catalog controls:

```sh
supabase link --project-ref <your-project-ref>
supabase db push
```

1. Change the placeholder `app` value in `backend/fly.toml` to a unique Fly app name.
2. From the repository root, create the Fly app and deploy:

   ```sh
   fly launch --config backend/fly.toml --no-deploy
   fly secrets set --config backend/fly.toml SUPABASE_URL="..." SUPABASE_SERVICE_ROLE_KEY="..." SUPABASE_JWT_SECRET="..." FIREBASE_SERVICE_ACCOUNT_JSON='{"type":"service_account",...}' FRONTEND_ORIGINS="https://<your-vercel-domain>,https://jhakkasbd.com" LOVABLE_API_KEY="..." LOVABLE_SEND_URL="..."
   fly deploy --config backend/fly.toml
   ```

3. Configure the Lovable auth webhook to use `https://<your-fly-app>.fly.dev/lovable/email/auth/webhook`. Point the existing Supabase `pg_cron` email queue job at `https://<your-fly-app>.fly.dev/lovable/email/queue/process`; it must keep sending the service-role key as its bearer token. The protected template preview endpoint is `/lovable/email/auth/preview`.
4. Confirm the service is healthy at `https://<your-fly-app>.fly.dev/health`.
5. In Admin > Meta Ads & Catalog, set and save the public storefront URL. Add `https://<your-fly-app>.fly.dev/meta/catalog.csv` as a scheduled data source in Meta Commerce Manager. The feed contains only products enabled in the admin catalog and derives availability from inventory. Match the catalog item ID to the product ID used by Pixel events.

`LOVABLE_SEND_URL` may be left unset if the email SDK uses its default endpoint.

## Vercel frontend

Import the same GitHub repository into Vercel and leave the project root at the repository root. The included `vercel.json` configures the TanStack/Vite build.

Set these project environment variables in Vercel:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY`
- `VITE_BACKEND_URL` — the backend origin, e.g. `https://<your-fly-app>.fly.dev` (no `/health` suffix)
- `VITE_FIREBASE_API_KEY`
- `VITE_FIREBASE_AUTH_DOMAIN`
- `VITE_FIREBASE_PROJECT_ID`
- `VITE_FIREBASE_STORAGE_BUCKET`
- `VITE_FIREBASE_MESSAGING_SENDER_ID`
- `VITE_FIREBASE_APP_ID`

Set `VITE_BACKEND_URL` to the Fly.io backend origin. The frontend authenticates users exclusively with Firebase (Google, email/password, and phone/password). Phone registration first verifies the number with Firebase SMS OTP; the Fly backend stores a scrypt-hashed password and issues a Firebase custom token for phone/password sign-in. Firebase Identity tokens are exchanged by Fly for short-lived Supabase database JWTs, so Supabase Auth is not used as a login provider and existing RLS policies keep working. Supabase still requires the legacy JWT secret for this database-token bridge. Existing Supabase user UUIDs are matched by email/phone to preserve customer records and staff roles. Apply all SQL migrations with `supabase db push` before deploying.

In Firebase Authentication, enable Google, Email/Password, and Phone providers; add local and Vercel production hostnames to Authorized domains. Create a Firebase Admin service account and configure its JSON only as the Fly secret `FIREBASE_SERVICE_ACCOUNT_JSON`. Never put Admin credentials, the Supabase service-role key, or JWT secret in Vercel or frontend `.env` files.

Phone-number password recovery currently requires support assistance; email accounts use Firebase password-reset email.

Deploy the frontend. The browser talks directly to Supabase; email webhook and queue processing run only on Fly.io.

## Repository layout

- `src/`: frontend application
- `backend/`: independent email API and Fly.io container/config
