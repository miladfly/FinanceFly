FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build && npm prune --omit=dev

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production PORT=3000 DATA_DIR=/app/data TZ=Asia/Tehran
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/client/dist ./client/dist
COPY package.json ./
COPY server ./server
COPY docker-entrypoint.sh /usr/local/bin/
VOLUME ["/app/data"]
EXPOSE 3000
HEALTHCHECK --interval=1m --timeout=5s --start-period=20s CMD wget -qO- http://127.0.0.1:3000/api/auth/status >/dev/null || exit 1
# the app runs as the unprivileged "node" user (see docker-entrypoint.sh)
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["node", "--disable-warning=ExperimentalWarning", "server/index.js"]
