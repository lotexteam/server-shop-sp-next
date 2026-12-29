# server-shop-sp-next

[Инструкции для агентов](AGENTS.md)

Next.js 16 (App Router, SSR) витрина каталога серверного оборудования. Полная
миграция с легаси React SPA `server-shop-sp-ui` (репозиторий сохранён в архиве,
из рабочей области удалён 2026-09-23) с сохранением дизайна 1:1.

| | |
|---|---|
| Каркас | Next.js 16 App Router, `output: 'standalone'`, Turbopack (dev) |
| UI | React 19 (client components), Tailwind CSS 3.4, Radix UI, framer-motion |
| SEO | Серверный `generateMetadata` через Storefront API `/seo/document`; JSON-LD и **контент** (H1/цена/характеристики/карточки) в SSR-HTML; `kind=not_found` → HTTP 404 |
| API | Laravel `/api/v1` (контракт: `server-shop/docs/STOREFRONT-API.md`) |
| Деплой | Docker: node:20-alpine standalone → сеть `shop` за Caddy |

## История миграции

- План и журнал: [`docs/MIGRATION-PLAN.md`](docs/MIGRATION-PLAN.md),
  [`docs/MIGRATION-LOG.md`](docs/MIGRATION-LOG.md).
- Исходная SPA-версия (Vite + react-router): репозиторий `server-shop-sp-ui`,
  остаётся нетронутой до конца параллельной эксплуатации.

## Запуск (dev)

```bash
npm install
cp .env.example .env   # указать NEXT_PUBLIC_API_BASE_URL бэкенда
npm run dev            # http://localhost:3000
```

Проверки: `npm run typecheck` (tsc --noEmit).

## Переменные окружения

См. [`.env.example`](.env.example):

- `NEXT_PUBLIC_API_BASE_URL` — база Storefront API (клиент + фолбэк сервера);
- `API_BASE_URL` — серверная копия (generateMetadata/SSR fetch), можно не
  задавать, если совпадает с публичной;
- `APP_URL` — канонический origin витрины (canonical/OG);
- `NEXT_PUBLIC_MEDIA_BASE_URL` — origin хранилища картинок (preconnect hint).

Важно: `NEXT_PUBLIC_*` вшиваются в бандл **на этапе build** — при смене значения
требуется пересборка образа (в отличие от SPA, где env тоже вшивался в бандл).

## Продуктовый запуск

```bash
cp .env.example .env.prod
docker compose -f docker-compose.prod.yml --env-file .env.prod up -d --build
```

Контейнер слушает **:80** (`CONTAINER_PORT`) и живёт в сети `shop` под алиасом
`STOREFRONT_ALIAS` — Caddy проксирует на него, как на nginx старой витрины,
**Caddyfile менять не нужно**. Healthcheck: `GET /api/healthz`.

Для прямого доступа без Caddy: `docker compose -f docker-compose.prod.yml -f
docker-compose.publish.yml --env-file .env.prod up -d` (порт `UI_PUBLISH`).

## Настройки карты и обновление

Карта на `/contacts` берётся из раздела «Настройки → Контакты» в admin-ui. Выберите iframe или MapLibre. При пустом поле карты или отсутствии координат выбранной MapLibre блок скрыт.

Для установки вместе с API и общим Caddy используйте `./scripts/deploy.sh --mode enterprise` в каталоге `server-shop`. Управляемый магазин обновляется командой `./scripts/update.sh` в том же каталоге. При переходе с Vite используйте там же `./scripts/update.sh --migrate-ui --dry-run`, затем `./scripts/update.sh --migrate-ui`.

Для отдельной Next-витрины с готовым `.env.prod` запустите в её каталоге `./scripts/update.sh --dry-run`, затем `./scripts/update.sh`. При необходимости задайте доступ Git или передайте `GH_TOKEN` через окружение. Скрипт использует сохранённые `PUBLISH_UI` и `UI_PUBLISH`, проверяет версию кода и образ, пропускает повторную локальную сборку при неизменной конфигурации. Для принудительной сборки есть `--force`. Настройки Caddy остаются у основного проекта.

Если старая установка выдала скриптам право запуска, обновление учитывает эту разницу при получении кода и проверке сборки. Изменения содержимого и правки в индексе Git останавливают обновление. Для управляемых витрин повторяйте запуск из каталога `server-shop`.

Для самостоятельного переноса Vite укажите `./scripts/update.sh --migrate --old-ui /путь/к/витрине --dry-run`. Проверьте сеть, алиас и адреса, затем повторите без `--dry-run`. Старые образы сохраняются для отката. Обычное обновление не запускает миграцию при отсутствии файла настроек.

## CI/CD (GitHub)

| Workflow | Что делает |
|---|---|
| `CI` (push/PR) | `npm run typecheck` + `next build` |
| `Images` (push main/tag v*) | GHCR `server-shop-sp-next` с build-args из repository Variables: `NEXT_PUBLIC_API_BASE_URL`, `NEXT_PUBLIC_MEDIA_BASE_URL`, `API_BASE_URL`, `APP_URL` |
| `Deploy` (tag v*/manual) | SSH → `scripts/update.sh` (сборка на сервере или pull из GHCR по `DEPLOY_STRATEGY`; smoke + автооткат) |

Secrets для Deploy: `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_SSH_KEY`,
`DEPLOY_PATH` (каталог этого репо на сервере). VM-lock (`/tmp/server-shop-deploy.lock`)
защищает от гонки с соседними витринами на той же VPS.

⚠️ `NEXT_PUBLIC_*` вшиваются в бандл **на этапе build** — смена значения =
пересборка образа (в отличие от `API_BASE_URL`/`APP_URL`, которые читаются
из env контейнера в рантайме).

## Структура

```
app/        маршруты App Router (тонкие серверные обёртки + generateMetadata)
src/views/  компоненты страниц (перенесены из src/pages SPA 1:1)
src/        components/ui/hooks/lib/store/data — без изменений из SPA
public/     статика + self-hosted шрифты Inter Variable
```

## Маршруты

`/`, `/catalog`, `/catalog/[slug]`, `/product/[slug]`, `/configurator`,
`/build/[token]`, `/checkout`, `/blog`, `/blog/[slug]`, `/contacts`,
`/account`, `/account/[tab]`, `/account/orders/[orderId]`, `/unsubscribe`,
`/privacy/withdraw` + 301-редиректы: `/cart→/checkout`,
`/about|/faq|/delivery|/warranty|/tradein|/services|/monitoring → /blog/*`.
