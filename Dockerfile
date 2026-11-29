# Chikuu: one image with the Node server, the content library and the web demo page.
# Start it with: docker compose up --build   then open http://localhost:3000

# 1) Build the content library (lesson packs) from content/ with the studio tools. Python standard library only.
FROM python:3.12-slim AS library
WORKDIR /src
COPY content content
COPY studio studio
RUN PYTHONIOENCODING=utf-8 python studio/library_build.py --out /out/library --quiet \
 && mkdir -p /out/library/images/real \
 && cp content/images/real/*.webp content/images/real/CREDITS.json /out/library/images/real/

# 2) The server.
FROM node:22-slim
ENV NODE_ENV=production
WORKDIR /app/server
COPY server/package.json server/package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY server/ ./
COPY apps/tv/assets/friends3d /app/apps/tv/assets/friends3d
COPY --from=library /out/library /app/library
# Public defaults: dev/test routes off. Keys are optional and come from the environment (see .env.example).
ENV PORT=3000 HOST=0.0.0.0 CHIKUU_DEV_ROUTES=0
EXPOSE 3000
USER node
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s \
  CMD node -e "fetch('http://127.0.0.1:3000/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "server.mjs"]
