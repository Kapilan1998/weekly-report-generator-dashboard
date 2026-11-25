# Frontend image: the Vite build served by nginx, which also forwards /api to the backend.
#
# Because the browser only ever talks to nginx, the SPA keeps calling relative /api paths
# exactly as it does under `npm run dev` - so there is no API URL baked into the bundle, no
# per-environment build, and no CORS configuration on the backend.

# ---- stage 1: build ----------------------------------------------------------------------
# Vite 8 needs Node ^20.19 or >=22.12.
FROM node:22-alpine AS build
WORKDIR /app

# Lockfile first, so `npm ci` is cached until a dependency actually changes.
COPY package.json package-lock.json ./
RUN npm ci

COPY . .
# Lint and typecheck as part of the build: the repo's standard is zero lint warnings and a
# clean `tsc -b`, and a broken build should fail here rather than ship.
# (`npm run build` is `tsc -b && vite build`.)
RUN npm run lint && npm run build

# ---- stage 2: serve ----------------------------------------------------------------------
FROM nginx:1.27-alpine

# The official nginx image runs envsubst over /etc/nginx/templates/*.template at start-up and
# writes the result to /etc/nginx/conf.d/. That is how BACKEND_URL reaches the config without
# rebuilding the image. It only substitutes variables that are actually set in the
# environment, so nginx's own $uri, $host etc. are left alone.
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html

# Where the backend container answers. "backend" is its service name in both compose files.
ENV BACKEND_URL=http://backend:8080

EXPOSE 80

HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1/ || exit 1
