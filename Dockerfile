#Stage 1: Development (Vite React.js App)

ARG NODE_VERSION=24.14.0-alpine

FROM node:${NODE_VERSION} AS builder

WORKDIR /app

COPY package.json package-lock.json ./

RUN npm ci

COPY . .

ARG VITE_API_BASE_URL=http://localhost:5002
ENV VITE_API_BASE_URL=${VITE_API_BASE_URL}

RUN npm run build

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