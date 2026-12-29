# shellcheck shell=bash
# Этап 1: безопасная загрузка без исполнения .env как shell-код
_dotenv_load_safe() {
  _f="$1"
  [ -f "$_f" ] || return 1
  [ "${DRY_RUN:-0}" = 1 ] || chmod 600 "$_f" 2>/dev/null || true
  while IFS= read -r _line || [ -n "$_line" ]; do
    _t="$(printf '%s' "$_line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$_t" in ''|'#'*) continue ;; esac
    case "$_t" in export\ *|export\	*) _t="$(printf '%s' "$_t" | sed -e 's/^export[[:space:]][[:space:]]*//')" ;; esac
    _k="$(printf '%s' "$_t" | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*=.*/\1/p')"
    [ -n "$_k" ] || continue
    _raw="$(printf '%s' "$_t" | sed -e "s/^[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=[[:space:]]*//")"
    case "$_raw" in
      \"*\") _val="$(printf '%s' "$_raw" | sed -e 's/^"//' -e 's/"[[:space:]]*\(#.*\)\?$//' -e 's/"$//')" ;;
      \'*\') _val="$(printf '%s' "$_raw" | sed -e "s/^'//" -e "s/'[[:space:]]*\(#.*\)\?\$//" -e "s/'\$//")" ;;
      *) _val="$(printf '%s' "$_raw" | sed -e 's/[[:space:]][[:space:]]*#[^$]*$//' -e 's/[[:space:]]*$//')" ;;
    esac
    printf -v "$_k" '%s' "$_val"
    export "${_k?}"
  done <"$_f"
}
load_prod_env() {
  local root="${1:-.}"
  if [ -f "$root/.env.prod" ]; then
    _dotenv_load_safe "$root/.env.prod"
  fi
}

require_gh_token() {
  if [ -z "${GH_TOKEN:-}" ]; then
    echo "Set GH_TOKEN in .env.prod (or export it)." >&2
    return 1
  fi
}

github_docker_login() {
  require_gh_token || return 1
  local user="${GH_USERNAME:-${GH_OWNER:-}}"
  [ -n "$user" ] || { echo "Set GH_USERNAME"; return 1; }
  echo "$GH_TOKEN" | docker login ghcr.io -u "$user" --password-stdin >/dev/null
}

github_basic_header() {
  # Git HTTPS wants Basic x-access-token:TOKEN, not Bearer.
  printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n'
}

# Имя пользователя для docker login ghcr.io: env → GitHub CLI (api user).
# Токен действует только на GitHub HTTPS, не попадает в URL origin.
github_git() {
  if [ -n "${GH_TOKEN:-}" ]; then
    GIT_TERMINAL_PROMPT=0 git -c "http.https://github.com/.extraHeader=Authorization: Basic $(github_basic_header)" "$@"
  else
    GIT_TERMINAL_PROMPT=0 git "$@"
  fi
}

# На старых установках chmod +x scripts/*.sh менял только бит исполнения.
# Одна настройка для проверки, checkout и merge, без записи в .git/config.
github_worktree_git() {
  git -c core.filemode=false "$@"
}

github_git_clean() {
  local dir="${1:-.}"
  if ! github_worktree_git -C "$dir" diff --quiet ||
      ! git -C "$dir" diff --cached --quiet; then
    echo "В $dir есть несохранённые изменения. Сохраните их перед обновлением." >&2
    github_worktree_git -C "$dir" status --short --untracked-files=no >&2
    return 1
  fi
}

github_git_fetch_and_pull() {
  local dir="${1:-.}" branch="${2:-}" current
  github_git_clean "$dir" || return 1
  current="$(git -C "$dir" rev-parse --abbrev-ref HEAD)" || return 1
  [ -n "$branch" ] || branch="$current"
  if [ "$branch" = HEAD ]; then
    echo "В $dir выбран тег. Укажите --ref-type branch --ref main или конкретный тег." >&2
    return 1
  fi
  github_git -C "$dir" fetch --quiet --no-tags origin "refs/heads/$branch" || return 1
  if [ "$current" != "$branch" ]; then
    if git -C "$dir" show-ref --verify --quiet "refs/heads/$branch"; then
      github_worktree_git -C "$dir" checkout --quiet "$branch" || return 1
    else
      github_worktree_git -C "$dir" checkout --quiet -b "$branch" FETCH_HEAD || return 1
    fi
  fi
  if ! git -C "$dir" merge-base --is-ancestor HEAD FETCH_HEAD; then
    echo "Ветка $branch в $dir содержит локальные коммиты. Автоматический сброс отменён." >&2
    return 1
  fi
  github_worktree_git -C "$dir" merge --quiet --ff-only FETCH_HEAD || return 1
}

github_git_pull() {
  github_git_fetch_and_pull "." "${1:-}"
}

github_checkout_tag() {
  local tag="$1"
  github_git_clean . || return 1
  github_git fetch --quiet --no-tags origin "refs/tags/$tag:refs/tags/$tag" || return 1
  github_worktree_git checkout --quiet --detach "refs/tags/$tag"
}
