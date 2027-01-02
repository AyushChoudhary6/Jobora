# syntax=docker/dockerfile:1.7

#Stage 1: Development (Vite React.js App)

ARG NODE_VERSION=24.14.0-alpine

FROM node:${NODE_VERSION} AS builder

WORKDIR /app

COPY package.json package-lock.json ./

RUN npm ci

COPY . .

ARG VITE_API_BASE_URL=http://localhost:5002
ENV VITE_API_BASE_URL=${VITE_API_BASE_URL}

RUN --mount=type=secret,id=frontend-env,target=/app/.env.production \
    for key in \
      VITE_FIREBASE_API_KEY \
      VITE_FIREBASE_AUTH_DOMAIN \
      VITE_FIREBASE_PROJECT_ID \
      VITE_FIREBASE_STORAGE_BUCKET \
      VITE_FIREBASE_MESSAGING_SENDER_ID \
      VITE_FIREBASE_APP_ID; do \
        if ! grep -qE "^${key}=.+" /app/.env.production; then \
          echo "Missing required frontend build variable: ${key}" >&2; \
          exit 1; \
        fi; \
    done && npm run build

#Stage 2: Serve static files with Node.js + `serve`

FROM node:${NODE_VERSION} AS runner

ENV NODE_ENV=production

WORKDIR /app

COPY --link --from=builder /app/dist ./dist

RUN npm ci
USER node

EXPOSE 3000

CMD ["npx","serve","-s","dist","-l","3000"]


#Production Stage
FROM nginx:stable-alpine AS production
RUN apk upgrade --no-cache
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
CMD ["nginx","-g","daemon off;"]