# Jobora DevOps Implementation Flow

This guide turns Jobora into a project with a repeatable build, automated checks, secure deployments, and observable production services. It is a plan and runbook: the tools and workflows below are **not all configured in the repository yet**.

## 1. What the project looks like today

- **Frontend:** React + Vite. `npm run build` creates `dist/`; `npm run lint` runs ESLint.
- **Backend:** Node.js + Express in `backend/`. It uses MongoDB/Mongoose, Firebase Admin, ImageKit, and AI/search integrations.
- **Frontend API URL:** `VITE_API_BASE_URL`, defaulting to `http://localhost:5000`.
- **Backend configuration:** the server loads `.env` from the repository root. It uses `PORT`, `MONGO_URI`, `CORS_ORIGIN`, Firebase service-account settings, and provider credentials.
- **Current hosting hint:** `vercel.json` configures Vite-style Vercel rewrites. It does not, by itself, deploy the Express backend.
- **Current automation:** no GitHub Actions workflow, Dockerfile, Compose file, or Terraform configuration is present.

## 2. Target delivery flow

```text
Developer
  │ feature branch + commit
  ▼
GitHub Pull Request
  │ GitHub Actions: lint → build → tests → security checks
  ▼
Review + merge to main
  │
  ├── Frontend: Vercel preview for PR; production deployment on main
  └── Backend: Render (or another Node container host); staging then production
          │
          ├── MongoDB Atlas
          ├── Firebase Auth / Firebase Admin
          ├── ImageKit and AI/search providers
          └── Logs, error tracking, uptime alerts
```

**Suggested first deployment:** keep the frontend on Vercel and deploy the backend as a separate Node service on Render. This matches the current Vercel setup and keeps the API independently deployable. Do not deploy a second copy of the frontend from the backend unless you intentionally choose a single-service architecture.

## 3. Phase 0 — prepare the app and accounts

### Choose services

Create or confirm accounts/projects for:

1. GitHub repository and GitHub Actions.
2. Vercel for the frontend.
3. Render (or equivalent) for the backend.
4. MongoDB Atlas for production data.
5. Firebase project for authentication and Firebase Admin.
6. ImageKit and any AI/search providers the enabled features use.

Use separate development/staging and production credentials and data where possible. Restrict database network access to the backend host rather than opening it to the world.

### Inventory environment variables

Configure values in each service's secret/environment settings; never put secret values in GitHub workflow files, source code, or this guide.

| Variable | Where it is used | Notes |
| --- | --- | --- |
| `VITE_API_BASE_URL` | Vercel frontend build | Public API origin, for example the deployed backend URL. Vite embeds `VITE_*` values in browser assets; never put secrets in them. |
| `MONGO_URI` | Backend | Use the production Atlas connection string. |
| `PORT` | Backend host | Usually supplied by the host; the server defaults to `5000`. |
| `CORS_ORIGIN` | Backend | Set to the exact frontend origin(s), comma-separated if needed. |
| `FIREBASE_SERVICE_ACCOUNT` | Backend | Firebase Admin JSON serialized as one secret value, or use `FIREBASE_SERVICE_ACCOUNT_PATH` with a securely mounted file. |
| `IMAGEKIT_PUBLIC_KEY`, `IMAGEKIT_PRIVATE_KEY`, `IMAGEKIT_URL_ENDPOINT` | Backend | Private key is server-only. |
| Provider API keys | Backend | Add only the keys required by the integrations you enable, such as Groq or Tavily. |

The repository `.gitignore` already excludes `.env` files and Firebase service-account JSON files. Keep that protection, and commit only a placeholder `.env.example` if you add one. Do not put real credentials in it.

**Before a public deployment:** audit the backend for hard-coded credential fallbacks (including ImageKit initialization in `backend/server.js`). Remove those fallbacks and require deployment secrets. Rotate any credential that has ever been committed or exposed; deleting it from the latest file does not invalidate it.

### Run locally

From the repository root:

```bash
npm ci
npm run lint
npm run build
npm start
```

For backend dependencies, install from the backend directory with `npm ci`. The backend's `npm start` runs `node server.js`; `npm run dev` invokes `nodemon`, which must be available for that script to work. Start the frontend separately with `npm run dev`. Set local environment variables in an ignored `.env` file and use local/development credentials.

## 4. Phase 1 — make GitHub the change-control path

1. Create short-lived branches such as `feature/<topic>` and `fix/<topic>`.
2. Open a pull request for every change; describe user impact and how it was checked.
3. Require at least one review and passing CI before merging to `main`.
4. Protect `main`: disallow force pushes and direct pushes; require the PR checks you add below.
5. Use GitHub Issues or Projects for work tracking. Keep deployment credentials out of issues and logs.

This makes the history of changes and reviews visible and provides an auditable route to production.

## 5. Phase 2 — CI with GitHub Actions

Add a workflow under `.github/workflows/` that runs on pull requests and pushes to `main`. Begin with checks supported by the existing manifests:

1. Check out the repository and set up the Node version you standardize on (declare it in the project/tooling first).
2. Run `npm ci` at the root.
3. Run `npm run lint`.
4. Run `npm run build`.
5. Install backend dependencies with `npm ci` in `backend/`.
6. Add backend tests before treating backend behavior as tested; there is no backend test script currently.
7. Upload build/test reports only when useful; do not upload `.env`, service-account files, or other secrets.

Start with required lint/build checks. Add tests as routes and services gain test coverage. A green build proves the frontend compiles, not that the API, database, or external providers work end-to-end.

### Dependency and source security checks

After the basic workflow is reliable, add:

- **Dependabot** for npm dependency and GitHub Actions updates.
- **CodeQL** for supported source-code security analysis.
- **Secret scanning/push protection** if available for the repository.
- Optional **SonarCloud** for maintainability/coverage reporting, if you configure a project and quality gate.

Review findings and update dependencies through PRs; do not make the checks silently informational if you intend to claim they block unsafe releases.

## 6. Phase 3 — containerize the backend

Docker makes the API's runtime repeatable between local development and the backend host. Add a backend `Dockerfile` that:

- Uses a supported, pinned Node LTS base image.
- Installs dependencies from `backend/package-lock.json` with `npm ci`.
- Runs as a non-root user.
- Copies only the files needed by the backend.
- Starts with `node server.js`.
- Does not copy `.env`, credentials, local `node_modules`, or uploaded user data into the image.

Add a root `.dockerignore` to exclude `.git`, `node_modules`, `dist`, `.env*`, service-account files, and other local-only data. Build and run the image locally, passing secrets at runtime rather than baking them into image layers:

```bash
docker build -f backend/Dockerfile -t jobora-api:local .
docker run --rm -p 5000:5000 --env-file .env jobora-api:local
```

Only use `--env-file .env` with a local ignored file; production secrets belong in the hosting platform's secret manager.

Add Docker Compose only if you want a convenient local multi-service setup. MongoDB Atlas can remain the shared managed database; do not accidentally point a production service at a local Compose database.

## 7. Phase 4 — continuous deployment

### Frontend on Vercel

1. Import the GitHub repository into Vercel and configure the project root/build settings for the Vite app.
2. Set `VITE_API_BASE_URL` to the backend URL in Vercel's Preview and Production environments.
3. Let Vercel create preview deployments for PRs and production deployments from `main`.
4. Confirm that `vercel.json` rewrites behave as intended for the React app's client-side routes.

### Backend on Render

1. Create a Node web service using the repository and `backend/` as the service root, or configure a Docker service using the backend Dockerfile.
2. Set the production start command to `npm start` (or use the image's start command).
3. Add backend environment variables in Render's secret settings.
4. Set `CORS_ORIGIN` to the Vercel production origin; add preview origins only if you intentionally support them.
5. Deploy a staging service first. Verify its health and API behavior before enabling production traffic.
6. Configure production deployment from `main`, preferably with a manual approval gate for a portfolio-grade release process.

Vercel and Render setting names can change; follow their current project setup screens. Never commit a provider token to make automated deployment easier. Prefer the hosting providers' GitHub integrations; if a workflow deploys directly, store the scoped deployment token as a GitHub Actions secret.

### Optional container registry

If you want to demonstrate image-based releases, have GitHub Actions build the backend image, tag it with the commit SHA, scan it, and push it to GitHub Container Registry (GHCR). Configure Render or another host to deploy that immutable tag. Avoid `latest` as the only deployment identifier because it does not tell you exactly which source revision is running.

## 8. Phase 5 — health, monitoring, and operations

The API currently responds at `GET /` with a simple running message. Before relying on it for production monitoring, add a dedicated health endpoint with clear semantics:

- **Liveness:** process is running; should not depend on external services.
- **Readiness:** service can accept requests; report database connectivity without exposing credentials or internal details.

Then configure:

- Host logs for backend startup, errors, and deployment revisions. Avoid logging tokens, resume contents, or personal information.
- An uptime monitor against the public health endpoint, with email/Slack alerts.
- Error tracking such as Sentry for frontend and backend exceptions, with PII scrubbing and source maps handled securely.
- A small dashboard for request/error rates and latency. Prometheus/Grafana is an optional later step; it requires adding metrics instrumentation and operating or buying a metrics backend.
- MongoDB Atlas backups and a documented restore check. A backup is not proven until a restore has been tested.

Add alerts with useful thresholds and owners; too many noisy alerts will be ignored.

## 9. Phase 6 — infrastructure as code (optional advanced step)

Once the manual deployment is stable, use Terraform to describe the cloud resources you can manage through a provider: service settings, database/network policies, DNS, and monitoring integrations. Keep Terraform state in a remote, access-controlled backend with locking. Do not store plaintext application secrets in state or commit state files. Use platform secret stores and least-privilege identities.

Infrastructure as code is valuable for repeatability, but it is not required to get the first safe CI/CD pipeline working. Add it only for resources supported by the chosen provider and avoid managing the same resource both manually and in Terraform.

## 10. Release checklist

Before merging/deploying:

- [ ] PR CI passes; changes have been reviewed.
- [ ] Frontend build and lint pass; backend tests pass for the behavior being changed.
- [ ] Dependencies and container image have been checked for known vulnerabilities.
- [ ] No credentials, user data, `.env`, or service-account files are in Git or build artifacts.
- [ ] Production secrets are configured in the correct environment and have been rotated if exposed.
- [ ] Frontend API URL and backend CORS origins match.
- [ ] Staging health/API checks pass against staging services and data.
- [ ] Production deploy is traceable to an immutable commit or image tag.
- [ ] Health monitoring, error reporting, and database backups are active.
- [ ] Rollback steps are known: redeploy the previous Vercel deployment and previous backend commit/image.

## 11. Suggested learning order

Implement one stage at a time and keep the workflow green:

1. **Git/GitHub:** branches, pull requests, review, branch protection.
2. **CI:** GitHub Actions for lint/build/tests.
3. **Secrets and security:** environment configuration, Dependabot, CodeQL, secret scanning.
4. **Cloud deployment:** Vercel frontend + Render backend + managed MongoDB.
5. **Containers:** backend Dockerfile, local image validation, then immutable image releases.
6. **Operations:** health checks, logs, error tracking, uptime alerts, backup restore drill.
7. **Infrastructure as code:** Terraform after the service architecture is stable.

This sequence avoids adding tools before the app has the checks or operational practices to make them useful.

## 12. Resume-ready project description

Only claim work you have actually implemented and can explain in an interview. Replace the bracketed values with measured results:

> Built a CI/CD workflow for a React/Vite and Node.js API application using GitHub Actions, Docker, and [Vercel/Render]. Automated linting, builds, and [tests/security scans], deployed preview and production environments, and managed runtime configuration through platform secrets. Added [health checks/logging/error monitoring] and reduced deployment time from [baseline] to [measured result].

Good evidence to collect as you build this:

- Link to the GitHub Actions workflow and a successful run.
- A PR preview URL and a production deployment tied to a commit.
- Docker image build/scan result if using GHCR.
- A screenshot or export of uptime/error monitoring with sensitive information removed.
- Actual deployment duration, check duration, and recovery/rollback outcome.

Do not list tools such as Terraform, Kubernetes, Prometheus, or SonarCloud on your resume unless you configured and used them in this project.
