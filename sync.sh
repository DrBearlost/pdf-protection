#!/usr/bin/env bash
# pdf-protection 同步脚本：本机已安装 skill (~/.minimax/skills/pdf-protection) <-> 本仓库
#   ./sync.sh status [msg]   查看差异
#   ./sync.sh push [msg]     本机改动 -> 仓库 -> 提交 -> 推送 GitHub
#   ./sync.sh pull           仓库(GitHub) -> 本机
#   ./sync.sh install        仓库 -> 本机（不拉取）
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="${PDF_PROTECTION_SKILL_DIR:-$HOME/.minimax/skills/pdf-protection}"
REMOTE="origin"
BRANCH="main"

FILES=(SKILL.md references/modes.md scripts/pdfcloak.py scripts/requirements.txt)

copy_repo_to_skill() {
  mkdir -p "$SKILL_DIR/references" "$SKILL_DIR/scripts"
  for f in "${FILES[@]}"; do
    mkdir -p "$SKILL_DIR/$(dirname "$f")"
    cp "$REPO_DIR/$f" "$SKILL_DIR/$f"
  done
  echo "installed -> $SKILL_DIR"
}

copy_skill_to_repo() {
  for f in "${FILES[@]}"; do
    if [ -f "$SKILL_DIR/$f" ]; then
      mkdir -p "$REPO_DIR/$(dirname "$f")"
      cp "$SKILL_DIR/$f" "$REPO_DIR/$f"
    fi
  done
}

cmd="${1:-status}"
case "$cmd" in
  status)
    rc=0
    for f in "${FILES[@]}"; do
      if ! diff -q "$REPO_DIR/$f" "$SKILL_DIR/$f" >/dev/null 2>&1; then
        echo "DIFF  $f"
        rc=1
      fi
    done
    [ "$rc" -eq 0 ] && echo "in sync: repo == $SKILL_DIR"
    exit "$rc"
    ;;
  install)
    copy_repo_to_skill
    ;;
  push)
    msg="${2:-sync: update pdf-protection skill from local install}"
    copy_skill_to_repo
    cd "$REPO_DIR"
    git add -A
    if git diff --cached --quiet; then
      echo "no changes to commit"
    else
      git commit -q -m "$msg"
      echo "committed: $msg"
    fi
    git push -q "$REMOTE" "$BRANCH"
    copy_repo_to_skill
    echo "pushed to $REMOTE/$BRANCH and installed locally"
    ;;
  pull)
    cd "$REPO_DIR"
    git pull -q --rebase "$REMOTE" "$BRANCH"
    copy_repo_to_skill
    ;;
  *)
    echo "usage: $0 {status|push [msg]|pull|install}" >&2
    exit 2
    ;;
esac
