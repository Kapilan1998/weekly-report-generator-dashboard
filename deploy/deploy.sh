#!/usr/bin/env bash
#
# Runs ON THE APP EC2 SERVER. Jenkins copies it to /opt/weekly-report/ and runs:
#
#   bash /opt/weekly-report/deploy.sh <ecr-registry> <image-tag> <aws-region>
#
# (Copied and run, rather than streamed in with `ssh ... bash -s < deploy.sh`: when a script
# arrives on stdin, any command inside it that reads stdin swallows the rest of the script.)
#
# Pulls the given image tag from ECR, restarts the stack on it, checks the result, and puts
# the previous release back if the new one is not healthy.
#
# The server authenticates to ECR with its IAM instance role, so no AWS keys live here.

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "usage: deploy.sh <ecr-registry> <image-tag> <aws-region>" >&2
    exit 2
fi

REGISTRY="$1"
TAG="$2"
REGION="$3"

APP_DIR=/opt/weekly-report
COMPOSE=(docker compose --env-file release.env -f docker-compose.yml)

cd "$APP_DIR"

if [[ ! -f app.env ]]; then
    echo "!! $APP_DIR/app.env is missing. Create it from deploy/app.env.example first" \
         "(see docs/DEPLOYMENT.md, step 6)." >&2
    exit 1
fi

# ---- helpers ---------------------------------------------------------------------------------

# The app answers through nginx, and nginx reaches the backend. Two checks, because each can
# fail on its own: the page proves nginx is serving, and the API call proves the /api proxy
# and the backend behind it both work.
smoke_test() {
    echo "==> Smoke test"

    if ! curl -fsS -o /dev/null http://localhost/; then
        echo "!! the frontend did not serve the page" >&2
        return 1
    fi

    # An empty login body is a validation error - 400 is the backend answering correctly.
    # 502/504 would mean nginx could not reach it.
    local code
    code=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
        -H 'Content-Type: application/json' -d '{}' http://localhost/api/auth/login)
    if [[ "$code" != "400" ]]; then
        echo "!! the API through nginx answered $code, expected 400" >&2
        return 1
    fi

    echo "    frontend OK, API through nginx OK"
}

rollback() {
    echo "!! Deploy of $TAG failed. Last backend logs:" >&2
    docker logs --tail 80 weekly-report-backend 2>&1 || true

    if [[ -f release.env.previous ]]; then
        cp release.env.previous release.env
        echo "==> Rolling back to $(grep IMAGE_TAG release.env)" >&2
        # Pulls again if the old images were pruned - the ECR login above is still valid.
        "${COMPOSE[@]}" up -d --remove-orphans || true
    else
        echo "!! No previous release to roll back to - this was the first deploy." >&2
    fi
    exit 1
}

# ---- deploy ----------------------------------------------------------------------------------

echo "==> Logging in to ECR ($REGISTRY)"
aws ecr get-login-password --region "$REGION" \
    | docker login --username AWS --password-stdin "$REGISTRY"

# Pull with the new release written to a side file first. If the pull fails - a tag that was
# never pushed, a network blip - nothing has changed: release.env still describes what is
# running, and the script stops here with the old stack untouched.
printf 'ECR_REGISTRY=%s\nIMAGE_TAG=%s\n' "$REGISTRY" "$TAG" > release.env.next

echo "==> Pulling $TAG"
docker compose --env-file release.env.next -f docker-compose.yml pull

# Only now switch over, keeping the release being replaced so a bad deploy can be undone.
if [[ -f release.env ]]; then
    cp release.env release.env.previous
fi
mv release.env.next release.env

echo "==> Starting $TAG"
# `up` waits for the backend's health check before starting nginx (depends_on:
# service_healthy), and fails if it turns unhealthy - Flyway errors, a wrong database
# password, an unreachable RDS. Not left to `set -e`: a failure here must roll back.
if "${COMPOSE[@]}" up -d --remove-orphans && smoke_test; then
    echo "==> $TAG is live"
else
    rollback
fi

# Old images are not needed to roll back - ECR keeps them - and a 30 GB disk fills up.
docker image prune -af >/dev/null 2>&1 || true

"${COMPOSE[@]}" ps
