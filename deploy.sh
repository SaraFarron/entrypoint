#!/usr/bin/env bash
# Cron-run deploy loop. Pulls this repo, then redeploys each app in apps.txt
# whose HEAD commit or env file changed since its last deploy attempt.
#
# No "set -e": one failing app must not stop the others. Each step that can
# fail returns 1, and deploy_all logs it.
set -uo pipefail

log() {
  printf '%s %s\n' "$(date -Is)" "$*"
}

load_env() {
  set -a
  # shellcheck disable=SC1091
  . ./.env || return 1
  set +a
}

pull_infra() {
  # A failed pull shouldn't block app deploys. They run from the current checkout.
  git pull --ff-only --quiet || log "infra git pull failed, continuing with current checkout"
}

deploy_app() {
  local name=$1 repo=$2 sha envsum key

  mkdir -p apps env state || return 1
  if [ -d "apps/$name/.git" ]; then
    git -C "apps/$name" fetch --quiet || return 1
  else
    git clone --quiet "$repo" "apps/$name" || return 1
  fi
  git -C "apps/$name" reset --hard --quiet origin/HEAD || return 1

  touch "env/$name.env" || return 1
  ln -sfn "$PWD/env/$name.env" "apps/$name/.env" || return 1

  sha=$(git -C "apps/$name" rev-parse HEAD) || return 1
  envsum=$(sha256sum "env/$name.env" | cut -d' ' -f1) || return 1
  key="$sha $envsum"
  if [ "$(cat "state/$name" 2>/dev/null)" = "$key" ]; then
    return 0
  fi

  log "$name: deploying ${sha:0:12}"
  # Record the key before deploying, so a broken build isn't retried every
  # minute. The next commit or env change retries it.
  printf '%s\n' "$key" > "state/$name" || return 1
  APP_HOST="$name.$DOMAIN" docker compose --project-directory "apps/$name" -p "$name" \
    up -d --build --remove-orphans || return 1
}

deploy_all() {
  local name repo
  # Read apps.txt on fd 3 so commands inside the loop can't consume its lines from stdin.
  while read -r name repo <&3; do
    case "$name" in
      ''|'#'*) continue ;;
    esac
    deploy_app "$name" "$repo" || log "$name: deploy failed"
  done 3< apps.txt
}

main() {
  # Run from the script's directory so .env, apps/, and state/ resolve.
  cd "$(dirname -- "$0")" || exit 1
  load_env || { log "cannot load .env"; exit 1; }

  # Non-blocking: if a previous run is still going, skip this one.
  exec 9>.deploy.lock || exit 1
  flock -n 9 || exit 0

  pull_infra
  # The landing page reads this copy to list every app, even if a deploy below fails.
  cp apps.txt landing/apps.txt || log "cannot copy apps.txt to landing/"
  deploy_all
  docker image prune -f >/dev/null || log "docker image prune failed"
}

# Called last so the whole file is parsed before it runs. A self-update from
# git pull can't change the code mid-run.
main "$@"
