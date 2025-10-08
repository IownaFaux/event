# ---- Base ----
FROM node:24-alpine AS base

# NODE_ENV: Fix to production to optimise for performance
# HOME: Define default working directory for the application user
# APP_GID: Defines the Group ID for the non-root application group.
# APP_GROUPNAME: Defines the group name for the non-root application group.
# APP_UID: Defines the User ID for the non-root application user.
# APP_USERNAME: Defines the username for the non-root application user.
ENV NODE_ENV=production \
    NODE_OPTIONS=--max-old-space-size=8192 \
    NEXT_TELEMETRY_DISABLED=1 \
    HOME=/app \
    APP_GID=1001 \
    APP_GROUPNAME=container-group \
    APP_UID=1001 \
    APP_USERNAME=container-user

RUN apk add --no-cache tzdata

# ---- Dependencies ----
FROM base AS deps
WORKDIR /app

# Install dependencies based on the preferred package manager
COPY package.json package-lock.json ./
RUN npm ci

# ---- Builder ----
FROM deps AS builder

# Copy all source files and build
COPY ./ ./

RUN apk add --no-cache libc6-compat

# Generate Prisma client and build
ENV PRISMA_CLI_BINARY_TARGETS=linux-musl
RUN npx prisma generate
RUN npm run build

# ---- Runner ----
FROM base AS runner
WORKDIR /app

# Set Prisma binary target for Alpine Linux
ENV PRISMA_CLI_BINARY_TARGETS=linux-musl

# Install curl for healthcheck in container definition
RUN apk add --update \
    curl \
    dumb-init \
    && rm -rf /var/cache/apk/*

# Copy built application
COPY --from=builder /app/public ./public
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static

# Copy Prisma files and all node_modules for runtime
COPY --from=builder /app/prisma ./prisma
COPY --from=builder /app/node_modules ./node_modules

# Create non-root user
RUN addgroup -g $APP_GID $APP_GROUPNAME && \
    adduser --shell /sbin/nologin --disabled-password \
    --uid $APP_UID --ingroup $APP_GROUPNAME $APP_USERNAME

# Set proper ownership for all application files
RUN chown -R $APP_USERNAME:$APP_GROUPNAME /app

USER $APP_USERNAME

# Documentation port purposes, able to use -P to dynamically expose to random port
EXPOSE 3000
ENV PORT=3000
ENV HOSTNAME="0.0.0.0"

ENTRYPOINT ["dumb-init", "--"]

# Fresh DB - Run once then use below command
CMD ["sh", "-c", "npx prisma migrate deploy && npx prisma generate && npm run seed && node server.js"]

# # Existing DB 
# CMD ["sh", "-c", "npx prisma migrate deploy && npx prisma generate && node server.js"]