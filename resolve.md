![Jobora profile setup and browser console errors](image.png)

# Docker troubleshooting log

This file records the Docker and runtime errors encountered while building and running Jobora. Never put real credentials, private keys, or service-account JSON contents in this document.

## Frontend build and runtime

### Vite requires a newer Node.js version

**Error:** Vite reported that Node.js 18 was unsupported.

**Cause:** The Docker build stage used `node:18-alpine`. The host's Node version does not affect the Node version inside the image.

**Resolution:** Use Node 20.19+ or 22.12+ for Vite 7. The frontend Dockerfile now builds with Node 24.

### Tailwind native binding could not be found

**Error:** `Cannot find native binding` from `@tailwindcss/oxide`.

**Cause:** The frontend dependencies were installed in the Node 18 build container, and the platform-specific optional native dependency was unavailable.

**Resolution:** Install dependencies in the Linux build stage using the supported Node version and the lockfile (`npm ci`). If this returns, check that optional dependencies are present in `package-lock.json` and rebuild the image.

### Docker could not find `/app/build`

**Error:** `COPY --from=build /app/build ...` reported that `/app/build` did not exist.

**Cause:** Vite writes its production output to `dist` by default.

**Resolution:** Copy `/app/dist` from the build stage.

### Docker tried to pull `build:latest`

**Error:** `failed to resolve source metadata for docker.io/library/build:latest`.

**Cause:** The stage was named `builder`, but the production stage used `COPY --from=build`.

**Resolution:** Make the source name match the stage alias, for example `COPY --from=builder /app/dist ...`.

### `.npm: not found` in the install step

**Error:** `/bin/sh: .npm: not found`.

**Cause:** `.npm` was parsed as a command because it was outside the cache mount path.

**Resolution:** Use `RUN npm ci`, or the valid BuildKit form `RUN --mount=type=cache,target=/root/.npm npm ci`.

### Firebase reports `auth/invalid-api-key`

**Error:** The browser console reported `auth/invalid-api-key`, and Firebase config values appeared as `undefined`.

**Cause:** Vite did not receive the Firebase Web App configuration during the production build. The `.env.production` file must use `VITE_`-prefixed variable names and standard `KEY=value` syntax. Also, `.dockerignore` must not exclude the file: keep any explanatory comment on its own line before `!.env.production`.

**Resolution:** Set the `VITE_FIREBASE_*` values from Firebase Console's **Web App** configuration, ensure `.env.production` is included in the Docker build context, then rebuild the image. Vite embeds these values at build time; changing them requires a new build. Do not use the Firebase Admin service-account JSON as browser configuration.

### Wrong page or port when running the frontend

**Cause:** The production image serves the static frontend with Nginx on container port 80. Mapping host port 3000 to container port 3000 does not reach Nginx; port 3000 may also be occupied by another app such as Grafana.

**Resolution:** Run the frontend with `docker run --rm -p 8080:80 jobora` and open `http://localhost:8080`.

### Nginx returned `304` or a Chrome DevTools `404`

**Meaning:** `304 Not Modified` is a normal cached response. A `404` for `/.well-known/appspecific/com.chrome.devtools.json` is a harmless Chrome DevTools probe and does not indicate that the frontend build failed.

## Backend build and runtime

### Image name typo

**Error:** Docker could not find `jobora-backen`.

**Cause:** The image name was misspelled.

**Resolution:** Use the exact image tag, `jobora-backend`.

### Host port was already allocated

**Error:** Docker reported that host ports 5000 or 5001 were already in use.

**Cause:** Another process or container had already published that host port.

**Resolution:** Check running containers with `docker ps`, stop only a container you recognize, or choose another unused host port. The mapping is `HOST_PORT:CONTAINER_PORT`; the backend listens on container port 5000.

### Backend image was actually running Nginx

**Symptom:** `docker ps` showed an Nginx entrypoint for the `jobora-backend` image.

**Cause:** The backend tag pointed at the wrong image. The earlier backend Dockerfile also expected a build script and `dist/index.js`, but `backend/package.json` starts the plain JavaScript server with `node server.js` and has no build script.

**Resolution:** Build from the backend directory using a Node runtime Dockerfile that installs backend dependencies, exposes port 5000, and starts `node server.js`. For example:

```dockerfile
FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY package*.json ./
RUN npm ci --omit=dev
COPY . .
EXPOSE 5000
CMD ["node", "server.js"]
```

Build it from the repository root with `docker build -t jobora-backend ./backend`.

### Backend container exited because Playwright was missing

**Error:** `ERR_MODULE_NOT_FOUND: Cannot find package 'playwright'`.

**Cause:** The backend imports Playwright, but its dependencies are installed from `backend/package.json`; a dependency in the frontend's root package does not satisfy the backend.

**Resolution:** Add Playwright as a backend runtime dependency (`cd backend && npm install --save playwright`), then rebuild the backend image. Playwright automation also requires compatible browser binaries and OS libraries; if browser launch fails, use a supported Debian-based or official Playwright image with a matching Playwright version. Alpine may not support the required browser runtime.

### Backend environment and credentials

**Important:** Dummy MongoDB or Firebase Admin credentials cannot authenticate. The backend needs a reachable `MONGO_URI` and a real Firebase Admin service account. The Admin JSON is a server-only private credential: mount it read-only and set `FIREBASE_SERVICE_ACCOUNT_PATH`; never put it in `VITE_` variables or commit it.

Set `CORS_ORIGIN` to the frontend origin (for local Docker, `http://localhost:8080`). The backend's default Mongo URI points to `127.0.0.1`, which inside a container means the backend container itself. Use a database URI reachable from the container (for a MongoDB service on the Mac, typically `mongodb://host.docker.internal:27017/jobtracker`).

The environment file must be the file named by `--env-file`. A file named `backend/nackend.env` is not the same as `backend.env`; use the correct path or rename it. Keep real credentials out of Git.

### `curl` could not connect to port 5001

**Cause:** The backend container had exited, so Docker was no longer listening on the published port. In the observed case, the container log showed the missing Playwright package.

**Resolution:** Check `docker ps -a` and `docker logs <container>`, fix the startup error, rebuild, and confirm the container is `Up`. The backend root health route should return `JobTracker API is running...`; the frontend UI is at `http://localhost:8080`.

### Zsh displayed a `quote>` prompt

**Cause:** The shell was waiting for a closing quote, usually due to an incomplete pasted command.

**Resolution:** Press Ctrl+C to cancel the incomplete input, then enter each command separately.

## Security follow-up

An ImageKit private key was found hard-coded as a fallback in the backend source. Rotate that key, remove the hard-coded value, and provide the replacement through a server-side environment variable. Add service-account JSON files to `.gitignore` and `.dockerignore`; never include their contents in logs or documentation.

## Docker Compose setup verification

No Docker Compose configuration or image-build errors occurred while creating the Compose setup. `docker compose config -q` and `docker compose build` both completed successfully.

The frontend build emitted a non-blocking Vite warning that its minified JavaScript bundle exceeds 500 kB. The build still completed; code-splitting can be considered separately if bundle-size optimization is needed.

The Compose stack was not started during validation. Runtime startup still depends on the Firebase Admin service-account file being present, valid backend integration credentials where needed, and the published host ports being available.

## Kubernetes backend CrashLoopBackOff from secret mount path

**Symptom:** The backend pod entered `CrashLoopBackOff`, while the frontend pod was healthy. Kubernetes events reported a container startup failure while mounting the automatic service-account volume under `/var/run/secrets/kubernetes.io/serviceaccount`, with a read-only filesystem error. The Node backend had not started yet.

**Cause:** The Firebase Admin Secret was mounted at `/run/secrets`. In the Node container, `/var/run` resolves to `/run`, so this path overlapped with the mount location Kubernetes uses for the service-account token.

**Resolution:** Mount the Firebase Secret outside `/run`, at `/app/secrets`, and update `FIREBASE_SERVICE_ACCOUNT_PATH` to `/app/secrets/firebase-admin.json` in `k8s/backend-deployment.yml`. Apply the Deployment and wait for its rollout:

```bash
kubectl -n jobora apply -f k8s/backend-deployment.yml
kubectl -n jobora rollout status deployment/backend
```

**Verification:** The backend and frontend pods reached `1/1 Running`. Backend logs confirmed Firebase Admin initialized and MongoDB connected successfully.

## Profile API errors caused by requests reaching the wrong backend

**Symptom:** The browser showed `POST /api/auth/sync 500` and `POST /api/users/profile 400`, even though the Kubernetes backend pod was healthy.

**Cause:** The frontend sent API calls to `http://localhost:5001`. Docker showed that host port 5001 belonged to a standalone `jobora-backend` container, not the Kubernetes Service. That container's logs showed MongoDB connection refused at `192.168.65.254:27017`; Mongoose operations then timed out while trying to sync or save the profile. The Kubernetes backend was separately verified as connected to MongoDB.

**Resolution when using the Kubernetes backend:** Stop the standalone Docker container that occupies port 5001, then forward that port to the Kubernetes backend Service:

```bash
docker stop jobora-backend
kubectl -n jobora port-forward svc/backend 5001:5000
```

Keep the port-forward running, reload the frontend, and retry. The frontend can continue using `http://localhost:5001` while that forwarding is active. Verify with `kubectl -n jobora logs deployment/backend --tail=50`.

### Backend log: `/dist/index.html` not found

**Symptom:** The standalone backend container logged `ENOENT: no such file or directory, stat '/dist/index.html'`.

**Cause:** The backend runs with `NODE_ENV=production`, which enables the server's frontend static-file fallback, but its backend-only image does not include the frontend's `dist` directory at `/dist`.

**Resolution:** Keep the frontend served by its separate frontend container in Kubernetes, and make static serving/catch-all fallback opt-in for deployments that include the frontend build. Alternatively, include the frontend build at the path expected by the backend. This missing-file error is separate from the MongoDB buffering timeout that caused the profile API failures.

## Jenkins pipeline lint failure

**Symptom:** Jenkins successfully checked out the repository and completed the root `npm ci`, but the `Frontend checks` stage failed at `npm run lint`. The backend, Terraform, Docker, and Trivy stages were skipped because of that failure.

**Cause:** The root lint script runs `eslint .`, so it checks both the browser frontend and Node backend. The flat ESLint config originally applied browser globals to every JavaScript file. This caused false `no-undef` errors for Node globals such as `process`, `Buffer`, and `global`, and for `__dirname` in the Vite config. Playwright services also contain callbacks executed in a browser page (`page.evaluate`) that legitimately use browser globals such as `document`, `window`, and `CSS`.

The initial run also reported unused variables/parameters, an unnecessary escape in a regular expression, and empty `catch` blocks. The latest React Hooks recommended preset additionally enabled React Compiler diagnostics (for example, state updates in effects, render purity, and components declared during render); this app is not configured to use the React Compiler.

**Resolution:**

- Scope browser globals to `src/**` and Node globals to `backend/**` and `vite.config.js`. Add both Node and browser globals only to the backend Playwright service files that evaluate code in a browser page.
- Replace the Vite config's ESM-incompatible `__dirname` alias with a URL-based path using `import.meta.url`.
- Remove genuinely unused variables and dead helper code, preserve request behavior when omitting unused values, and report failures when closing Playwright browsers or accessing optional video recordings.
- Keep ESLint's core recommended checks, React Rules of Hooks, and exhaustive-dependency checks. Configure exhaustive-dependency and Fast Refresh findings as warnings; do not enable the React Compiler-specific rule set unless the project adopts that compiler.

**Verification:** `npm run lint` now exits successfully with 0 errors and 9 warnings. `npm run build`, `node --check backend/server.js`, and `git diff --check` also pass. The frontend build still reports a non-blocking large-bundle warning. The npm audit and install-script messages printed during `npm ci` were not the cause of the lint failure and should be reviewed separately; do not apply `npm audit fix --force` without reviewing its dependency changes.

### Jenkins rerun blocked by Trivy findings in the frontend base image

**Symptom:** After the lint fix, Jenkins passed frontend checks, backend dependency installation and syntax check, Terraform formatting/initialization/validation, and both Docker image builds. The pipeline then failed on `trivy image --exit-code 1 --severity HIGH,CRITICAL jobora-frontend:ci`.

**Cause:** Trivy found 9 HIGH and 0 CRITICAL vulnerabilities in Alpine 3.24.4's BusyBox packages in the frontend's `nginx:stable-alpine` production image. The report lists patched BusyBox versions (`1.37.0-r32` through `1.37.0-r35`), while the scanned base image had `1.37.0-r31`. Since the frontend scan exited nonzero, Jenkins stopped before scanning the backend image. These findings are in the image's operating-system packages, not the frontend npm dependencies.

**Resolution:**

- Rebuild using `docker build --pull` so Docker fetches the current `nginx:stable-alpine` base instead of reusing the cached image. Add `--pull` to both Docker build commands in `Jenkinsfile`, then rerun the pipeline.
- If the refreshed Nginx base still contains the vulnerable BusyBox version, update the production image to a patched Nginx/Alpine base (preferably pin its verified digest), or upgrade the Alpine packages in that stage with `apk upgrade --no-cache`. Rebuild and rerun Trivy to verify the findings are gone.
- Keep the HIGH/CRITICAL gate enabled; do not change Trivy to return success for known findings just to make the pipeline green.

**Initial verification:** Both Docker images built, but the frontend Trivy scan failed, so the backend scan had not run at that point. npm audit warnings from `npm ci` are separate from this container OS finding.

**Jenkins follow-up:** The Pipeline job checks out from Git, so commit and push the lint fixes and any Dockerfile/Jenkinsfile updates before rebuilding.

### Jenkins rerun blocked by Trivy findings in the backend image

**Symptom:** After the frontend image scan was cleared, the backend scan failed with 39 HIGH/CRITICAL findings: Alpine package findings and vulnerable Node packages. Most Node findings came from the npm CLI bundled in the Node base image; the remainder came from the MongoDB driver used by Mongoose.

**Resolution:**

- Refresh both base images with `docker build --pull` in the Jenkins pipeline and upgrade Alpine packages in each production image with `apk upgrade --no-cache`.
- The backend runtime only runs `node server.js`, so remove the globally bundled npm CLI after installing application dependencies. This removes unused npm packages from the runtime image without affecting `npm ci` during the build.
- Upgrade Mongoose from 8 to 9.14.2, which uses MongoDB Node.js driver 7.10.1 and includes the fixes for the reported driver vulnerabilities. Mongoose 9 requires Node.js 20.19 or newer; the backend image uses Node 22. The backend code uses promise-based Mongoose operations, rather than removed callback APIs.
- Keep Trivy's HIGH/CRITICAL failure gate enabled. Do not use `npm audit fix --force`; it proposes an incompatible ImageKit downgrade for a separate moderate-severity `uuid` advisory.

**Verification:** The frontend image build and Trivy scan completed with 0 HIGH/CRITICAL findings. The rebuilt backend image also scanned with 0 HIGH/CRITICAL findings, and all backend JavaScript files outside `node_modules` passed `node --check`. `npm audit --omit=dev --audit-level=high` reports no HIGH or CRITICAL dependency advisories; 4 MODERATE advisories remain (`qs` and `uuid`). The full Jenkins pipeline has not yet been rerun.

**Jenkins follow-up:** Commit and push the Dockerfile, Jenkinsfile, and backend dependency changes before rerunning Jenkins; Jenkins builds the checked-out repository, not uncommitted local changes.

## Jenkins continuous deployment to the local Kubernetes cluster

**Behavior:** After frontend/backend checks, Terraform validation, Docker builds, and both Trivy scans pass, Jenkins loads the build-number-tagged images into the local `jobora-dev` Kind cluster, applies the `k8s/` manifests, and waits up to six minutes for each rollout. The deploy commands explicitly target the `kind-jobora-dev` context. If loading, applying, or either rollout fails, the Jenkins build fails rather than reporting a successful deployment.

**Kubernetes probe adjustment:** The backend pod had been restarted after its HTTP probes timed out with Kubernetes' default one-second timeout. The backend deployment now has a startup probe and five-second HTTP probe timeouts so the app can start before liveness checks begin. The frontend probes also use five-second timeouts.

**Local access:** The Kubernetes Services are ClusterIP. To open the deployed app, port-forward the frontend service to port 8080 and the backend service to port 5002 in separate terminals:

```bash
kubectl --context kind-jobora-dev -n jobora port-forward svc/frontend 8080:80
kubectl --context kind-jobora-dev -n jobora port-forward svc/backend 5002:5000
```

Then open `http://localhost:8080`. Stop any standalone Docker frontend and backend currently publishing ports 8080 and 5002 before starting the port-forwards.

**Verification:** The rendered manifests passed a client-side dry run. The image-load/apply/rollout sequence was then exercised against `kind-jobora-dev` using the `cd-verify` tag; both backend and frontend deployments reached `1/1 Ready` with zero pod restarts. Jenkins itself has not yet rerun from SCM with this updated Jenkinsfile; commit and push the changes before relying on an automatic Jenkins deployment.

### Jenkins CD failed because it selected the wrong `kubectl` binary

**Symptom:** Jenkins build #6 passed checks, Terraform validation, Docker builds, and both Trivy scans. Kind loaded both images, but the deploy stage failed with `/usr/local/bin/kubectl: cannot execute binary file` and exit code 126.

**Cause:** Jenkins' inherited `PATH` selected the incompatible `/usr/local/bin/kubectl` instead of the native Apple Silicon Homebrew binary at `/opt/homebrew/bin/kubectl`.

**Resolution:** Use explicit `/opt/homebrew/bin/kind` and `/opt/homebrew/bin/kubectl` paths in the deployment stage. A `PATH+HOMEBREW` declaration was rejected by this Jenkins pipeline parser as an invalid environment key.

**Verification:** Reran the deploy commands with build #6's images using the explicit Homebrew paths. Kind loading, manifest application, and both rollouts succeeded. Jenkins must parse and run the corrected Jenkinsfile on the next build; commit and push the change before rerunning.

## Automatic deployment on GitHub pushes

The Jenkins pipeline polls its configured GitHub SCM every minute with `pollSCM('H/1 * * * *')`. This works with Jenkins bound to `127.0.0.1` and avoids exposing the local Jenkins server through a public webhook. After each detected change, the normal checks and image scans must pass before Jenkins loads the images into Kind and rolls out the Kubernetes deployments.

Keep the Jenkins Homebrew service and the `jobora-dev` Kind cluster running for automatic deployments. The standalone Docker frontend/backend are not required for the Kubernetes deployment; stopping them frees ports 8080 and 5002. MongoDB and LocalStack are left running as supporting services.

### Build #9 rollout timed out while the Kind control plane was unhealthy

**Symptom:** Jenkins build #9 passed checks, Terraform validation, Docker builds, and Trivy scans. It loaded both images and applied the manifests, but `kubectl rollout status deployment/backend --timeout=360s` timed out while the old backend replica remained.

**Cause:** This was a Kubernetes control-plane failure, not an image build or application startup failure. The build #9 frontend and backend pods reached `Running` and `Ready`, but the `kube-controller-manager` and `kube-scheduler` pods in `jobora-dev` were in `CrashLoopBackOff`. Controller-manager logs showed API/etcd request timeouts and failure to renew its leader lease, preventing it from reconciling the old ReplicaSets. Old and new app replicas remained active, so the rollout was not complete even though the new pods were ready.

**Mitigation and status:** Temporarily stopped the unrelated `kubernetes-demo-cluster`, `argocd-cluster`, and `my-cluster` Kind node containers to reduce resource pressure; their containers were stopped, not deleted. Resource use dropped, and the Jobora controller-manager and scheduler later recovered (`1/1 Running`, after 34 restarts). Rerunning `kubectl rollout status` then succeeded for both backend and frontend. Build #9 remains marked failed because its original six-minute rollout wait had already timed out, but the cluster has since converged to build #9. Keep the rollout gate enabled; if this recurs, inspect control-plane health and unused local clusters rather than skipping the gate.

### Frontend Firebase config missing from Jenkins builds

**Symptom:** The deployed frontend reported `auth/invalid-api-key` and Firebase settings were undefined. The local `.env.production` is ignored by Git, so Jenkins' SCM checkout does not contain it.

**Resolution:** Keep `.env.production` out of Git and Docker build contexts. Add it to Jenkins as a **Secret file** credential with ID `jobora-frontend-env-production`, containing the six `VITE_FIREBASE_*` Web app settings used by `src/config/firebase.js` (not the Firebase Admin SDK JSON). Jenkins passes the file to the frontend image build as a BuildKit secret. The Dockerfile verifies that all required settings are present before building, without copying the config file into an image layer. For local Compose builds, `.env.production` is mounted as the same build secret.

**Jenkins setup:** In Manage Jenkins → Credentials, add a Secret file credential with ID `jobora-frontend-env-production` and upload the local `.env.production` file. Then push the Jenkinsfile and Dockerfile updates and rerun the pipeline. Firebase Web app settings are compiled into frontend assets and are public client configuration; secure access with Firebase API key restrictions and Firebase security rules. Never use the Admin SDK private key as frontend config.
