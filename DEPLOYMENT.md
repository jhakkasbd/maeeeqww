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

Fill `.env` with the Supabase URL and publishable key. Fill `backend/.env` with the Supabase URL, Supabase service-role key, and Lovable API key. Keep secrets out of Git.

The backend health check is `http://localhost:8081/health`. The frontend checks this endpoint and shows its animated store-opening screen until the backend reports healthy.

## Fly.io backend

1. Change the placeholder `app` value in `backend/fly.toml` to a unique Fly app name.
2. From the repository root, create the Fly app and deploy:

   ```sh
   fly launch --config backend/fly.toml --no-deploy
   fly secrets set --config backend/fly.toml SUPABASE_URL="..." SUPABASE_SERVICE_ROLE_KEY="..." LOVABLE_API_KEY="..." LOVABLE_SEND_URL="..."
   fly deploy --config backend/fly.toml
   ```

3. Configure the Lovable auth webhook to use `https://<your-fly-app>.fly.dev/lovable/email/auth/webhook`. Point the existing Supabase `pg_cron` email queue job at `https://<your-fly-app>.fly.dev/lovable/email/queue/process`; it must keep sending the service-role key as its bearer token. The protected template preview endpoint is `/lovable/email/auth/preview`.
4. Confirm the service is healthy at `https://<your-fly-app>.fly.dev/health`.

`LOVABLE_SEND_URL` may be left unset if the email SDK uses its default endpoint.

## Vercel frontend

Import the same GitHub repository into Vercel and leave the project root at the repository root. The included `vercel.json` configures the TanStack/Vite build.

Set these project environment variables in Vercel:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY`
- `VITE_BACKEND_URL` — the backend origin, e.g. `https://<your-fly-app>.fly.dev` (no `/health` suffix)

Deploy the frontend. The browser talks directly to Supabase; email webhook and queue processing run only on Fly.io.

## Repository layout

- `src/`: frontend application
- `backend/`: independent email API and Fly.io container/config
