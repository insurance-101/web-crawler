#!/usr/bin/env bash
# scripts/cloud_setup.sh — Claude Code 클라우드 세션(claude.ai/code) 설치
#
# .claude/settings.json 의 SessionStart 훅이 세션을 열 때마다 부른다.
# 로컬에서는 아무것도 하지 않는다 — CLAUDE_CODE_REMOTE=true 인 클라우드 VM 에서만 돈다.
# 이미 설치된 단계는 건너뛰므로 같은 VM 에서 세션을 다시 열면(resume) 몇 초 안에 끝난다.
#
# 클라우드 VM 은 Ubuntu 24.04 · root · 매 세션 새 VM 이라 venv 를 만들지 않고
# 시스템 python 에 바로 깐다(PEP 668 보호는 이 VM 한정으로 끈다).
#
# 수동 실행(로컬 리눅스에서 시험할 때):  bash scripts/cloud_setup.sh --force
#
# 이 스크립트는 언제나 exit 0 으로 끝난다. 실패한 단계는 [WARN] 으로 알리고
# 다음에 실행할 명령을 남긴다 — 설치 하나가 막혔다고 세션 시작이 막히면 안 된다.
#
# ⚠ 클라우드에서 되는 일은 정찰과 profile.json 갱신까지다(.claude/skills/web-crawler/references/crawl-operations.md "원격 전용 환경").
#   데이터센터 IP · 로컬 Chrome CDP 불가 · cookies.json 미포함 → 대량 수집은 로컬에서.

set -u

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ] && [ "${1:-}" != "--force" ]; then
  exit 0
fi

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO" || exit 0

export PIP_BREAK_SYSTEM_PACKAGES=1
export PIP_DISABLE_PIP_VERSION_CHECK=1
export PIP_ROOT_USER_ACTION=ignore

PY="$(command -v python3 || command -v python || true)"
WARNS=0

say()  { echo "[cloud_setup] $*"; }
warn() { echo "[cloud_setup] [WARN] $*"; WARNS=$((WARNS + 1)); }

if [ -z "$PY" ]; then
  warn "python 을 찾지 못함 — 설치 중단. 환경 이미지 확인 필요."
  exit 0
fi

say "python: $PY ($("$PY" --version 2>&1))"

# ---------------------------------------------------------------- 1/3 Python deps
if "$PY" -c "import scrapling.fetchers, openpyxl, protego, curl_cffi, playwright, patchright" 2>/dev/null; then
  say "1/3 Python deps — 이미 설치됨, 건너뜀"
else
  say "1/3 Python deps — pip install -r requirements.txt (첫 세션은 1~3분)"
  if ! "$PY" -m pip install -q -r requirements.txt --progress-bar off; then
    warn "pip 설치 실패. 재시도: $PY -m pip install -r requirements.txt"
  fi
fi

# ---------------------------------------------------------------- 2/3 Chromium
# scrapling install = playwright install chromium. 기본 네트워크(Limited)의 허용 목록에는
# Playwright 브라우저 CDN 이 없어서 막힐 수 있다 — 막히면 경고만 남기고 넘어간다.
# 이 경우 사다리 1·2·4단(HTTP)은 그대로 되고, 브라우저 단(3·5단)만 안 된다.
if ls -d "$HOME"/.cache/ms-playwright/chromium* >/dev/null 2>&1; then
  say "2/3 Chromium — 이미 있음, 건너뜀"
elif command -v scrapling >/dev/null 2>&1; then
  say "2/3 Chromium — scrapling install"
  if ! timeout 240 scrapling install >/dev/null 2>&1; then
    warn "Chromium 다운로드 실패. 환경 네트워크를 Full 로 하거나 Allowed domains 에" \
         "playwright.azureedge.net, cdn.playwright.dev, playwright.download.prss.microsoft.com 을 넣은 뒤" \
         "'scrapling install' 재실행. 그 전까지 브라우저 단(DynamicFetcher·StealthyFetcher)은 사용 불가."
  fi
else
  warn "scrapling CLI 가 없음(1단계 실패 여파). 1단계를 먼저 해결."
fi

# ---------------------------------------------------------------- 3/3 agent-browser
# 브라우저는 따로 받지 않는다(agent-browser install 생략) — VM 에 Chrome for Testing 이
# 미리 깔려 있고 CHROME_PATH 가 그 경로를 가리킨다. 정찰 시:
#   agent-browser --executable-path "$CHROME_PATH" open <URL>
if command -v agent-browser >/dev/null 2>&1; then
  say "3/3 agent-browser — 이미 설치됨, 건너뜀"
elif command -v npm >/dev/null 2>&1; then
  say "3/3 agent-browser — npm install -g agent-browser"
  if ! npm install -g agent-browser --silent >/dev/null 2>&1; then
    warn "agent-browser 설치 실패. 재시도: npm install -g agent-browser"
  fi
else
  warn "npm 이 없어 agent-browser 를 건너뜀."
fi

if [ -n "${CHROME_PATH:-}" ]; then
  say "정찰용 Chrome: $CHROME_PATH  (agent-browser 는 --executable-path \"\$CHROME_PATH\" 로 띄운다)"
fi

# ---------------------------------------------------------------- 요약
if [ "$WARNS" -eq 0 ]; then
  say "완료 — 검증은 '$PY scripts/preflight.py'"
else
  say "경고 ${WARNS}건 — 위 [WARN] 줄의 명령으로 해결한 뒤 '$PY scripts/preflight.py' 로 검증"
fi
say "클라우드는 정찰·profile.json 갱신까지. 대량 수집은 로컬에서 (.claude/skills/web-crawler/references/crawl-operations.md)."
exit 0
