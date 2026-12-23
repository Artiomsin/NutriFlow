FROM oven/bun:1-debian

WORKDIR /app
RUN chown bun:bun /app
USER bun

# Copy lockfile and manifest first to leverage Docker layer caching.
COPY --chown=bun:bun package.json bun.lock ./
RUN bun install --frozen-lockfile

# Copy application source, migrations, and scripts.
COPY --chown=bun:bun tsconfig.json drizzle.config.ts ./
COPY --chown=bun:bun src ./src
COPY --chown=bun:bun drizzle ./drizzle
COPY --chown=bun:bun scripts ./scripts

ENV NODE_ENV=production
ENV PORT=3000

EXPOSE 3000

HEALTHCHECK --interval=15s --timeout=5s --start-period=20s --retries=3 \
  CMD bun -e "fetch('http://127.0.0.1:3000/api/health/ready').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

CMD ["bun", "run", "src/main.ts"]
