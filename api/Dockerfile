FROM node:24-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY drizzle ./drizzle
COPY src ./src
USER node
EXPOSE 3000
CMD ["sh", "-c", "node src/db/migrate.js && exec node src/index.js"]
