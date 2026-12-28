# shellcheck shell=bash
# ─────────────────────────────────────────────────────────────────────────────
# Миграция Vite-витрины (server-shop-sp-ui) → Next.js (server-shop-sp-next).
# Вызывается из scripts/update.sh:
#   ./scripts/update.sh --migrate [...]          # явная миграция
#   ./scripts/update.sh                          # авто: нет .env.prod + рядом
#                                                # старая витрина → миграция
# Глобальные входы (заполняет парсер update.sh):
#   OLD_UI       — путь к старой витрине (пусто = авто-поиск рядом)
#   DRY_RUN      — 1 = показать план без действий
#   KEEP_IMAGES  — 1 = не удалять образы старой витрины
# Требования: ROOT задан, lib-github.sh загружен, VM lock уже взят update.sh.
# ─────────────────────────────────────────────────────────────────────────────

# Поиск старой витрины: явно указанный путь (с .env.prod) или соседние каталоги.
detect_old_ui() {
  if [ -n "${OLD_UI:-}" ]; then
    [ -f "$OLD_UI/.env.prod" ] && { printf '%s\n' "$OLD_UI"; return 0; }
    return 1
  fi
  local _cand="$ROOT/../server-shop-sp-ui"
  [ -f "$_cand/.env.prod" ] || return 1
  printf '%s\n' "$_cand"
}

_mig_run() { # dry-run-безопасный exec
  if [ "${DRY_RUN:-0}" -eq 1 ]; then echo "  [dry-run] $*"; else "$@"; fi
}

do_migrate() {
  local _old
  if ! _old="$(detect_old_ui)"; then
    echo "✗ Не найден каталог старой витрины с .env.prod." >&2
    echo "  Укажите: ./scripts/update.sh --migrate --old-ui /path/to/server-shop-sp-ui" >&2
    return 1
  fi
  OLD_UI="$(cd "$_old" && pwd)"

  # ── 1. Чтение env старой витрины и конвертация ───────────────────────────
  load_prod_env "$OLD_UI"
  local OLD_API="${VITE_API_BASE_URL:-}"
  local OLD_APP_URL="${VITE_APP_URL:-}"
  local OLD_MEDIA="${VITE_MEDIA_BASE_URL:-}"
  local OLD_ALIAS="${STOREFRONT_ALIAS:-}"
  local OLD_PROJECT="${COMPOSE_PROJECT_NAME:-server-shop-sp-ui}"
  local OLD_NETWORK="${SHOP_NETWORK:-server-shop_shop}"
  local OLD_DEPLOY_STRATEGY="${DEPLOY_STRATEGY:-build}"
  local _publish="${PUBLISH_UI:-n}" _binding="${UI_PUBLISH:-${UI_PORT:-}}"
  if [ "$OLD_UI" = "$ROOT" ]; then echo "Старый и новый каталоги совпадают." >&2; return 1; fi
  if [ "${DRY_RUN:-0}" = 0 ]; then
    local owners owner
    owners="$(docker ps -a --filter "label=com.docker.compose.project=$OLD_PROJECT" --format '{{.Label "com.docker.compose.project.working_dir"}}')"
    while IFS= read -r owner; do
      [ -z "$owner" ] || [ "$(cd "$owner" && pwd -P)" = "$(cd "$OLD_UI" && pwd -P)" ] || {
        echo "Проект $OLD_PROJECT принадлежит другому каталогу." >&2; return 1; }
    done <<<"$owners"
  fi
  if [ "$_publish" = true ]; then _publish=y; fi
  if [ "$_publish" = y ] && [ -z "$_binding" ]; then
    echo "Не задан UI_PUBLISH прежней витрины. Для общего Caddy используйте server-shop/scripts/update.sh --migrate-ui." >&2
    return 1
  fi
  if grep -Fq 'Written by server-shop' "$OLD_UI/.env.prod" && [ "${DRY_RUN:-0}" = 0 ]; then
    echo "Этой витриной управляет server-shop. Запустите ./scripts/update.sh --migrate-ui в каталоге своего магазина, чтобы обновить и Caddy." >&2
    return 1
  fi
  if [ -z "$OLD_API" ] || [ -z "$OLD_APP_URL" ]; then
    echo "✗ В $OLD_UI/.env.prod нет VITE_API_BASE_URL / VITE_APP_URL — не из чего строить конфиг." >&2
    return 1
  fi
  # Прод-алиас: из старого .env.prod; fallback — дефолт compose старой витрины.
  [ -n "$OLD_ALIAS" ] || OLD_ALIAS="${OLD_PROJECT}-storefront"

  echo "==> Старая витрина:  $OLD_UI"
  echo "==> Новая (Next.js): $ROOT"
  echo "    API:      $OLD_API"
  echo "    APP_URL:  $OLD_APP_URL"
  echo "    MEDIA:    ${OLD_MEDIA:--}"
  echo "    Сеть:     $OLD_NETWORK"
  echo "    Прод-алиас Caddy upstream: $OLD_ALIAS:80"

  # ── 2. Генерация .env.prod новой витрины (если нет) ──────────────────────
  if [ ! -f "$ROOT/.env.prod" ]; then
    echo "==> [1/4] Создаю .env.prod из старого (VITE_* → NEXT_*)…"
    if [ "${DRY_RUN:-0}" -eq 1 ]; then
      echo "  [dry-run] cat > $ROOT/.env.prod (значения выше)"
    else
      {
        echo "# Сгенерировано scripts/update.sh --migrate $(date -u +%FT%TZ) из $OLD_UI/.env.prod"
        echo "DEPLOY_STRATEGY=$OLD_DEPLOY_STRATEGY"
        echo "GH_USERNAME=${GH_USERNAME:-}"
        echo "GH_OWNER=${GH_OWNER:-}"
        echo "GH_REPO=server-shop-sp-next"
        echo "GITHUB_REPOSITORY_OWNER=${GITHUB_REPOSITORY_OWNER:-${GH_OWNER:-}}"
        echo "IMAGE_TAG=${IMAGE_TAG:-latest}"
        echo
        echo "# Baked into the client bundle at build time"
        echo "NEXT_PUBLIC_API_BASE_URL=$OLD_API"
        echo "NEXT_PUBLIC_MEDIA_BASE_URL=$OLD_MEDIA"
        echo "API_BASE_URL=$OLD_API"
        echo "APP_URL=$OLD_APP_URL"
        echo
        echo "# Migration switch"
        echo "STOREFRONT_ALIAS=$OLD_ALIAS"
        echo "SHOP_NETWORK=$OLD_NETWORK"
        echo "STOREFRONT_CONTAINER_NAME=${OLD_PROJECT}-next-web"
        echo "COMPOSE_PROJECT_NAME=${OLD_PROJECT}-next"
        echo "CONTAINER_PORT=80"
        echo "PUBLISH_UI=$_publish"
        echo "UI_PUBLISH=$_binding"
        if [ "${OLD_API%/api/v1}" = "${OLD_APP_URL%/}" ]; then echo "NEXT_ASSET_PREFIX=/shop-next"; fi
      } >"$ROOT/.env.prod"
      chmod 600 "$ROOT/.env.prod"
      echo "    OK: $ROOT/.env.prod"
    fi
  else
    echo "==> [1/4] .env.prod уже существует — использую его (проверьте STOREFRONT_ALIAS)."
  fi
  # Перезагружаем env новой витрины (в т.ч. если он существовал до запуска)
  if [ "${DRY_RUN:-0}" = 0 ]; then unset COMPOSE_PROJECT_NAME STOREFRONT_CONTAINER_NAME; fi
  load_prod_env "$ROOT"
  local NEW_ALIAS_PROD="${STOREFRONT_ALIAS:-$OLD_ALIAS}"
  [ -n "$NEW_ALIAS_PROD" ] || { echo "✗ STOREFRONT_ALIAS пуст — Caddy не знает, куда вести." >&2; return 1; }
  local NEW_ALIAS_CANARY="${COMPOSE_PROJECT_NAME:-$OLD_PROJECT}-canary"
  if [ "${DRY_RUN:-0}" = 0 ]; then
    if [ "$_publish" = y ] && { [ "${UI_PUBLISH:-}" != "$_binding" ] || [ ! -f docker-compose.publish.yml ]; }; then
      echo "Проверьте публикацию порта и docker-compose.publish.yml." >&2
      return 1
    fi
    [ "${COMPOSE_PROJECT_NAME:-$OLD_PROJECT}" != "$OLD_PROJECT" ] && [ "$NEW_ALIAS_PROD" = "$OLD_ALIAS" ] &&
      [ "${SHOP_NETWORK:-}" = "$OLD_NETWORK" ] && [ "${APP_URL:-}" = "$OLD_APP_URL" ] ||
      { echo "Конфигурации принадлежат разным сайтам или совпадают имена проектов." >&2; return 1; }
    GIT_COMMIT="$(git rev-parse HEAD)"
    export GIT_COMMIT
  fi

  # Команды возврата используют настройки прежнего проекта, включая порт.
  _legacy_compose() (
    cd "$OLD_UI" || return 1
    unset COMPOSE_PROJECT_NAME STOREFRONT_CONTAINER_NAME STOREFRONT_ALIAS UI_PUBLISH PUBLISH_UI IMAGE_TAG GIT_COMMIT
    load_prod_env "$OLD_UI"
    local files=(-f docker-compose.prod.yml)
    if [ "$_publish" = y ] && [ -f docker-compose.publish.yml ]; then files+=(-f docker-compose.publish.yml); fi
    docker compose -p "$OLD_PROJECT" "${files[@]}" --env-file .env.prod "$@"
  )
  local COMPOSE_PROD=(docker compose -f docker-compose.prod.yml --env-file .env.prod)

  # ── 3. Canary-деплой (прод-алиас ещё занят старым контейнером) ───────────
  echo "==> [2/4] Canary-деплой Next-контейнера (алиас: $NEW_ALIAS_CANARY)…"
  _mig_run env STOREFRONT_ALIAS="$NEW_ALIAS_CANARY" "${COMPOSE_PROD[@]}" up -d --build

  if [ "${DRY_RUN:-0}" -eq 0 ]; then
    echo "    Smoke canary…"
    local _try=0
    until "${COMPOSE_PROD[@]}" exec -T web wget -qO- http://127.0.0.1:80/api/healthz >/dev/null 2>&1; do
      _try=$((_try + 1))
      [ "$_try" -lt 12 ] || { echo "Next не готов. Старая витрина работает." >&2; return 1; }
      sleep 2
    done
    if ! "${COMPOSE_PROD[@]}" exec -T web wget -qO- http://127.0.0.1:80/api/healthz >/dev/null \
       || ! "${COMPOSE_PROD[@]}" exec -T web wget -qO- http://127.0.0.1:80/ | grep -i "<title" >/dev/null; then
      echo "✗ Canary не прошёл smoke — сайт НЕ тронут (работает старый контейнер)." >&2
      "${COMPOSE_PROD[@]}" logs web --tail 50 >&2 || true
      return 1
    fi
    echo "    Canary OK."
  fi

  # ── 4. Переключение: стоп старый → Next с прод-алиасом ───────────────────
  echo "==> [3/4] Переключение: остановка старой витрины ($OLD_PROJECT)…"
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    echo "  [dry-run] cd $OLD_UI && docker compose -f docker-compose.prod.yml --env-file .env.prod down"
  else
    if ! _legacy_compose down; then
      echo "Не удалось штатно остановить прежнюю витрину. Переключение отменено." >&2
      return 1
    fi
  fi

  echo "==> [4/4] Запуск Next-контейнера с прод-алиасом $NEW_ALIAS_PROD…"
  if [ "$_publish" = y ]; then COMPOSE_PROD+=(-f docker-compose.publish.yml); fi
  if ! _mig_run env STOREFRONT_ALIAS="$NEW_ALIAS_PROD" "${COMPOSE_PROD[@]}" up -d --no-build; then
    echo "Переключение не удалось. Восстанавливаю прежнюю витрину." >&2
    _legacy_compose up -d --no-build
    return 1
  fi

  # ── 5. Внешний smoke + откат ────────────────────────────────────────────
  if [ "${DRY_RUN:-0}" -eq 0 ]; then
    echo "==> Внешний smoke ${APP_URL:-}…"
    local _ext_ok=0 _int_ok=0
    if command -v curl >/dev/null 2>&1; then
      curl -fsS -m 20 -o /dev/null "${APP_URL:-http://localhost}" && _ext_ok=1
    else
      wget -qO- "${APP_URL:-http://localhost}" >/dev/null 2>&1 && _ext_ok=1
    fi
    _try=0
    while [ "$_try" -lt 12 ]; do
      if "${COMPOSE_PROD[@]}" exec -T web wget -qO- http://127.0.0.1:80/api/healthz >/dev/null 2>&1; then
        _int_ok=1
        break
      fi
      _try=$((_try + 1))
      sleep 2
    done

    if [ "$_int_ok" -eq 1 ] && [ "$_ext_ok" -eq 1 ]; then
      echo "✓ МИГРАЦИЯ ЗАВЕРШЕНА: ${APP_URL:-} обслуживает Next.js (${NEW_ALIAS_PROD})."
    elif [ "$_int_ok" -eq 1 ]; then
      echo "! Контейнер Next работает (внутренний smoke OK), но внешний URL не отвечает."
      echo "  Проверьте Caddy/DNS. Отката НЕ делаю (новый контейнер жив)."
      echo "  Логи: ${COMPOSE_PROD[*]} logs web"
    else
      echo "✗ Новый контейнер не прошёл smoke — АВТООТКАТ на старую витрину…" >&2
      "${COMPOSE_PROD[@]}" down || true
      _legacy_compose up -d --no-build || return 1
      echo "  Старая витрина поднята обратно. Диагностика: ${COMPOSE_PROD[*]} logs web" >&2
      return 1
    fi

    # .deploy-state — цель будущих откатов обычного update.sh
    printf '%s\n%s\n%s\n%s %s\n' "${IMAGE_TAG:-latest}" \
      "$(git symbolic-ref --short HEAD 2>/dev/null || echo main)" \
      "$(git rev-parse HEAD 2>/dev/null || echo unknown)" \
      "$(date +%s)" "ok" >"$ROOT/.deploy-state"
    chmod 600 "$ROOT/.deploy-state" 2>/dev/null || true
  else
    echo "  [dry-run] Проверка внутреннего и внешнего адреса."
  fi

  echo "Образы сохраняются для отката. Дальнейшие обновления — ./scripts/update.sh"
}
