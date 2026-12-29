#!/usr/bin/env bash
# Обновление витрины server-shop-sp-next. Домены и Caddy обслуживает server-shop.
#   ./scripts/update.sh                             текущая ветка, сохранённые порты
#   ./scripts/update.sh --dry-run                   только план
#   ./scripts/update.sh --ref-type tag --ref v1.2.3 тег релиза
#   ./scripts/update.sh --ref-type branch --ref main
#   ./scripts/update.sh --no-sync                   без получения кода
#   ./scripts/update.sh --force                     повторить сборку
#   ./scripts/update.sh --migrate --old-ui /path [--dry-run]  явный переход с Vite
# DEPLOY_STRATEGY в .env.prod — build (по умолчанию), pull или pull-or-build.
FORCE=0
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/scripts/lib-github.sh"
cd "$ROOT"

REF_TYPE="branch"
REF_NAME=""
NO_SYNC=0
MIGRATE=0
OLD_UI=""
DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --ref-type) REF_TYPE="${2:-branch}"; shift 2 ;;
    --ref-type=*) REF_TYPE="${1#--ref-type=}"; shift ;;
    --ref) REF_NAME="${2:-}"; shift 2 ;;
    --ref=*) REF_NAME="${1#--ref=}"; shift ;;
    --no-sync) NO_SYNC=1; shift ;;
    --migrate) MIGRATE=1; shift ;;
    --old-ui) OLD_UI="${2:-}"; shift 2 ;;
    --old-ui=*) OLD_UI="${1#--old-ui=}"; shift ;;
    --force) FORCE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --keep-images) shift ;; # прежние образы теперь всегда сохраняются
    --help|-h) awk 'NR>1 {if (!/^#/) exit; sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
    *) echo "Unknown: $1" >&2; exit 1 ;;
  esac
done

if [ -n "$OLD_UI" ] && [ "$MIGRATE" != 1 ]; then echo "--old-ui применяется вместе с --migrate." >&2; exit 1; fi
case "$REF_TYPE" in tag|branch) ;; *) echo "Допустимые типы: branch, tag" >&2; exit 1 ;; esac
if [ "$REF_TYPE" = tag ] && [ -z "$REF_NAME" ]; then echo "Для тега нужен --ref." >&2; exit 1; fi
if [ -n "$REF_NAME" ]; then
  [[ "$REF_NAME" != -* ]] && git check-ref-format "refs/heads/$REF_NAME" || exit 1
fi
if [ "$MIGRATE" != 1 ] && [ ! -f .env.prod ]; then
  echo "Нет .env.prod. Запустите ./scripts/deploy.sh --mode enterprise из каталога server-shop." >&2
  exit 1
fi
if [ "$MIGRATE" = 1 ] && [ ! -f "$ROOT/scripts/lib-migrate.sh" ]; then
  echo "Для переноса используйте ./scripts/update.sh --migrate-ui в проекте server-shop." >&2
  exit 1
fi
LOCK_DIR="${DEPLOY_LOCK_DIR:-/tmp/server-shop-deploy.lock}"
_vm_lock() {
  _t=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    _o="$(cat "$LOCK_DIR/owner" 2>/dev/null || echo unknown)"
    if [ "$_t" -ge 600 ]; then echo "VM lock занят >600s ($_o)" >&2; return 1; fi
    [ "$_t" -eq 0 ] && echo "  Жду VM lock (занят: $_o)…"
    sleep 5; _t=$((_t + 5))
  done
  printf '%s %s %s %s' "$(date -u +%FT%TZ)" "$([ "$MIGRATE" -eq 1 ] && echo migrate || echo update)" "${COMPOSE_PROJECT_NAME:-?}" "$$" >"$LOCK_DIR/owner" 2>/dev/null || true
  trap 'rm -f "$LOCK_DIR/owner"; rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}
if [ "$DRY_RUN" != 1 ]; then _vm_lock || exit 1; fi
# ── Режим миграции ──────────────────────────────────────────────────────────
if [ "$MIGRATE" -eq 1 ]; then
  # shellcheck disable=SC1091
  . "$ROOT/scripts/lib-migrate.sh"
  do_migrate
  exit $?
fi

load_prod_env "$ROOT"
DEPLOY_STRATEGY="${DEPLOY_STRATEGY:-build}"
case "$DEPLOY_STRATEGY" in build|pull|pull-or-build) ;; *) echo "Проверьте DEPLOY_STRATEGY" >&2; exit 1 ;; esac
if [ "$DRY_RUN" = 1 ]; then
  echo "[dry-run] ${COMPOSE_PROJECT_NAME:-витрина} · ${REF_NAME:-текущая ветка} · $DEPLOY_STRATEGY"
  echo "  Сайт ${APP_URL:-—} · API ${NEXT_PUBLIC_API_BASE_URL:-—}"
  echo "  Публикация ${PUBLISH_UI:-n} · ${UI_PUBLISH:-только Docker} · Caddy без изменений"
  exit 0
fi

COMPOSE=(docker compose -f docker-compose.prod.yml --env-file .env.prod)
if [ "${PUBLISH_UI:-}" = y ] || [ "${PUBLISH_UI:-}" = true ]; then
  if [ -f docker-compose.publish.yml ]; then
    COMPOSE=(docker compose -f docker-compose.prod.yml -f docker-compose.publish.yml --env-file .env.prod)
  else
    echo "Недостаёт docker-compose.publish.yml" >&2; exit 1
  fi
fi
STATE="$ROOT/.deploy-state"
PREV_TAG=""
BRANCH=""
PREV_SHA=""
if [ -f "$STATE" ]; then
  PREV_TAG="$(sed -n '1p' "$STATE")"
  BRANCH="$(sed -n '2p' "$STATE")"
  PREV_SHA="$(sed -n '3p' "$STATE" 2>/dev/null || true)"
fi
[ -n "$BRANCH" ] || BRANCH="$(git symbolic-ref --short HEAD 2>/dev/null || echo main)"

echo "1/3 · Код витрины"
if [ "$NO_SYNC" = 0 ]; then
  if [ "$REF_TYPE" = tag ]; then
    github_checkout_tag "$REF_NAME"
    IMAGE_TAG_ARG="${REF_NAME#v}"
  else
    BRANCH="${REF_NAME:-$(git symbolic-ref --short HEAD 2>/dev/null || echo "$BRANCH")}"
    github_git_pull "$BRANCH"
    IMAGE_TAG_ARG="${IMAGE_TAG:-latest}"
  fi
else
  IMAGE_TAG_ARG="${IMAGE_TAG:-latest}"
fi
NEW_SHA="$(git rev-parse HEAD)"
export GIT_COMMIT="$NEW_SHA"
if [ -n "${GH_TOKEN:-}" ] && [ "$DEPLOY_STRATEGY" != build ]; then
  github_docker_login || echo "  GHCR login не удался" >&2
fi
if [ -n "${COMPOSE_PROJECT_NAME:-}" ]; then
  owners="$(docker ps -a --filter "label=com.docker.compose.project=$COMPOSE_PROJECT_NAME" --format '{{.Label "com.docker.compose.project.working_dir"}}')"
  while IFS= read -r owner; do
    [ -z "$owner" ] || [ "$(cd "$owner" 2>/dev/null && pwd -P)" = "$(pwd -P)" ] || {
      echo "Имя $COMPOSE_PROJECT_NAME занято витриной из $owner." >&2
      exit 1
    }
  done <<<"$owners"
fi
IMAGE="$(IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" config --images)"
IMG_BASE="${IMAGE%:*}"
signature="$(IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" config | git hash-object --stdin)"
previous="$(sed -n '5p' "$STATE" 2>/dev/null || true)"
image_id="$(docker image inspect --format '{{.Id}}' "$IMAGE" 2>/dev/null || true)"
echo "2/3 · $IMAGE ($DEPLOY_STRATEGY)"
DEPLOYED=""
deploy_build() {
  if [ "$FORCE" != 1 ] && [ "$NEW_SHA" = "$PREV_SHA" ] && [ -n "$image_id" ] &&
      [ "$previous" = "$signature $image_id" ] && github_worktree_git diff --quiet HEAD; then
    IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" up -d --no-build --pull never || return 1
    DEPLOYED="актуальный образ"
  else
    IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" build web || return 1
    IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" up -d --no-build --pull never || return 1
    DEPLOYED="build"
  fi
}
deploy_pull() {
  IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" pull || return 1
  IMAGE_TAG="$IMAGE_TAG_ARG" "${COMPOSE[@]}" up -d --no-build --pull never || return 1
  DEPLOYED="pull"
  return 0
}
if [ "$DEPLOY_STRATEGY" = "pull" ]; then
  deploy_pull || { echo "  ✗ Образ $IMAGE_TAG_ARG недоступен в GHCR — fallback ЗАПРЕЩЁН в режиме pull (production). Проверьте images workflow." >&2; exit 1; }
elif [ "$DEPLOY_STRATEGY" = "pull-or-build" ]; then
  deploy_pull || {
    echo "  Образ $IMAGE_TAG_ARG недоступен в GHCR — собираю на сервере (явный pull-or-build)"
    deploy_build
  }
else
  deploy_build
fi

echo "3/3 · Проверка HTTP и настроек API"
smoke() {
  local attempt=0
  until "${COMPOSE[@]}" exec -T web wget -qO- http://127.0.0.1:80/api/healthz >/dev/null 2>&1; do
    attempt=$((attempt+1))
    [ "$attempt" -lt 12 ] || return 1
    sleep 2
  done
  "${COMPOSE[@]}" exec -T web wget -qO- http://127.0.0.1:80/ | grep -i "<title" >/dev/null || return 1
  if [ -n "${NEXT_PUBLIC_API_BASE_URL:-}" ] && [ "${NEXT_PUBLIC_API_BASE_URL#http://127.0.0.1}" = "$NEXT_PUBLIC_API_BASE_URL" ]; then
    NEXT_PUBLIC_API_BASE_URL="${NEXT_PUBLIC_API_BASE_URL}" "${COMPOSE[@]}" exec -T -e NEXT_PUBLIC_API_BASE_URL web sh -c 'grep -rqF -- "$NEXT_PUBLIC_API_BASE_URL" /app/.next/static' || {
      echo "  ✗ В клиентском бандле нет $NEXT_PUBLIC_API_BASE_URL — задайте vars NEXT_PUBLIC_* в GitHub (Settings → Variables)" >&2
      return 1
    }
  fi
  return 0
}
smoke_external() {
  # Внешняя доступность через Caddy (домен/TLS/маршрут)
  _url="${APP_URL:-}"
  case "$_url" in
    https://*|http://*)
      if command -v curl >/dev/null 2>&1; then
        curl -fsS -m 15 -o /dev/null "$_url" || return 1
        curl -fsS -m 15 "$_url" | grep -i "<title" >/dev/null || return 1
      else
        wget -qO- "$_url" 2>/dev/null | grep -i "<title" >/dev/null || return 1
      fi
      ;;
    *) return 0 ;; # localhost/dev — внешний smoke неприменим
  esac
  return 0
}

if smoke; then
  if ! smoke_external; then
    warn_msg="Внутренний smoke OK, но внешний URL ${APP_URL:-?} не отвечает — проверьте Caddy/DNS/TLS (деплой НЕ откатываю, контейнер новый работает)"
    echo "  ! $warn_msg" >&2
  fi
  image_id="$(docker image inspect --format '{{.Id}}' "$IMAGE")"
  if [ "$DEPLOYED" = pull ] || ! github_worktree_git diff --quiet HEAD; then signature=; fi
  umask 077
  printf '%s\n%s\n%s\n%s %s\n%s %s\n' "$IMAGE_TAG_ARG" "$BRANCH" "$NEW_SHA" "$(date +%s)" ok "$signature" "$image_id" >"$STATE"
  chmod 600 "$STATE"
  echo "OK ($DEPLOYED): ${APP_URL:-} | API: ${NEXT_PUBLIC_API_BASE_URL:-} | alias: ${STOREFRONT_ALIAS:-?}"
  exit 0
fi

echo "✗ Smoke не прошёл — откатываюсь (предыдущий тег)" >&2
if [ -n "$PREV_TAG" ] && [ "$PREV_TAG" != "$IMAGE_TAG_ARG" ]; then
  if IMAGE_TAG="$PREV_TAG" "${COMPOSE[@]}" pull 2>/dev/null \
     || docker image inspect "$IMG_BASE:$PREV_TAG" >/dev/null 2>&1; then
    if IMAGE_TAG="$PREV_TAG" "${COMPOSE[@]}" up -d --no-build --pull never && smoke; then
      if [ -n "$PREV_SHA" ] && [ "$PREV_SHA" != unknown ]; then
        github_worktree_git checkout "$PREV_SHA" 2>/dev/null || github_worktree_git checkout "$BRANCH" 2>/dev/null || true
      fi
      printf '%s\n%s\n%s\n%s %s\n' "$PREV_TAG" "$BRANCH" "$(git rev-parse HEAD 2>/dev/null || echo unknown)" "$(date +%s)" "rolled-back" >"$STATE"
      chmod 600 "$STATE"
      echo "  Откат на $PREV_TAG выполнен — сайт работает на предыдущей версии (git+state тоже откачены)." >&2
      exit 1
    fi
  fi
  echo "  Автооткат не удался. Вручную: IMAGE_TAG=$PREV_TAG ${COMPOSE[*]} up -d" >&2
else
  echo "  Предыдущий тег неизвестен — автоотката нет. Логи: ${COMPOSE[*]} logs web" >&2
fi
exit 1
