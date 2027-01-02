FROM node:22-alpine
RUN apk upgrade --no-cache
WORKDIR /app
ENV NODE_ENV=production
COPY package*.json ./
RUN npm ci --omit=dev && npm uninstall --global npm
COPY . .
EXPOSE 5000
CMD ["node", "server.js"]