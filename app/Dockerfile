# ═══════════════════════════════════════════════════════════════════════════════
# Multi-stage Dockerfile for the SaaS Time-Tracker API
#
# Stages:
#   base        – shared Node.js base + non-root user
#   deps        – install ALL dependencies (including devDeps for build)
#   builder     – compile TypeScript → JavaScript
#   development – hot-reload dev target (used by docker-compose)
#   production  – minimal final image with only runtime deps (used by K8s)
# ═══════════════════════════════════════════════════════════════════════════════
ARG NODE_VERSION=20

# ── base ──────────────────────────────────────────────────────────────────────
FROM node:${NODE_VERSION}-alpine AS base
WORKDIR /app
# Patch Alpine OS packages + create a non-root user
RUN apk upgrade --no-cache \
    && addgroup -S appgroup && adduser -S appuser -G appgroup
ENV NODE_ENV=production

# ── deps ──────────────────────────────────────────────────────────────────────
FROM base AS deps
COPY package.json package-lock.json* ./
# Install ALL dependencies (dev included) for the build step
RUN npm ci --include=dev

# ── builder ───────────────────────────────────────────────────────────────────
FROM deps AS builder
COPY tsconfig.json ./
COPY src ./src
RUN npm run build

# ── development ───────────────────────────────────────────────────────────────
# Used by docker-compose for local hot-reload development
FROM deps AS development
ENV NODE_ENV=development
COPY tsconfig.json ./
COPY src ./src
USER appuser
EXPOSE 3000
CMD ["npx", "ts-node-dev", "--respawn", "--transpile-only", "src/index.ts"]

# ── production ────────────────────────────────────────────────────────────────
# Minimal final image — only production deps + compiled JS
FROM base AS production
# Copy only prod dependencies
COPY package.json package-lock.json* ./
RUN npm ci --omit=dev \
    && npm cache clean --force \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx /opt/yarn*

# Copy compiled output from builder
COPY --from=builder /app/dist ./dist

# Drop to non-root user before the process starts
USER appuser

EXPOSE 3000

# Health check at the Docker level (Kubernetes probes are configured separately)
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://localhost:3000/healthz || exit 1

CMD ["node", "dist/index.js"]
