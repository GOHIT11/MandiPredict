# Deployment

The Flutter web client deploys to Vercel. The FastAPI service and MySQL database must be hosted separately because Vercel's static output cannot connect to MySQL running on a personal computer. `render.yaml` describes the API service; use a managed MySQL provider for the database.

## API and database

1. Create a managed MySQL-compatible database and provision the existing Mandi Predict schema/data in it. The local MySQL service on your PC is not reachable by the public API host.
2. Deploy this repository to Render using the included Blueprint (`render.yaml`). For TiDB Cloud Starter, set `DB_HOST`, `DB_USER`, and `DB_PASSWORD` from its Connect dialog. The blueprint uses the verified database `mandi_predict_cloud_retry` on port `4000` and enables TLS certificate and endpoint verification. Set `CORS_ORIGINS` to the exact Vercel production origin and any Preview origins that need access, comma-separated; update it after the first Vercel project URL is assigned if needed.
3. Set the Render service's `GEMINI_API_KEY` if the Field Assistant should use Gemini. The rest of the API starts without it, but AI answers use the configured fallback.
## Vercel (Flutter web)

1. Import this repository into Vercel and keep the project root at the repository root.
2. Add `API_BASE_URL` to the Vercel project's Production and Preview environment variables. Set it to the HTTPS origin of the deployed API, with no trailing slash (for example, `https://mandi-predict-api.onrender.com`).
3. Deploy. `vercel.json` runs `scripts/vercel-build.sh`, which downloads the pinned Flutter 3.50.3 SDK, restores Dart packages, and builds `build/web`.
4. Copy the Vercel production origin into Render's `CORS_ORIGINS` and redeploy the API if it was not set before the first deployment.

The build intentionally stops with a clear error if `API_BASE_URL` is missing, so a published bundle cannot silently target localhost.

Never commit `.env` files or production secrets. Keep the existing database schema and credentials private. The API service checks `/health` for readiness.
