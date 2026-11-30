# Build from the repository root: docker build -f api/Dockerfile .
FROM node:24-alpine AS web
WORKDIR /web
COPY app/package.json app/package-lock.json ./
RUN npm ci
COPY app ./
RUN npm run build

FROM node:24-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY api/package.json api/package-lock.json ./
RUN npm ci --omit=dev
COPY api/drizzle ./drizzle
COPY api/src ./src
COPY --from=web /web/dist ./dist
USER node
EXPOSE 3000
CMD ["sh", "-c", "node src/db/migrate.js && exec node src/index.js"]
