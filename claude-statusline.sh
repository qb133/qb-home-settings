#!/usr/bin/env bash
# Claude Code status line.
#
# Portable across macOS (stock /bin/bash 3.2) and Linux/WSL (bash 5.x):
# no bash 4+ syntax, no GNU-only flags, no byte-oriented tr on UTF-8.

# ASCII digits only; rejects empty, negative, float and junk values.
is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

# Compact token count into the variable named $1: 567, 1.2k, 46k, 258k, 1.3M.
# One decimal below 100 of a unit, a trailing ".0" dropped; integer math only.
fmt_tokens() {
    local n=$2 unit=k div=1000 t
    if [ "$n" -lt 1000 ]; then printf -v "$1" '%s' "$n"; return; fi
    # Switch to M where k would round up to 1000k.
    [ "$n" -ge 999500 ] && { unit=M; div=1000000; }
    t=$(( (n * 10 + div / 2) / div ))   # tenths of a unit, rounded
    if [ "$t" -ge 1000 ]; then
        printf -v "$1" '%d%s' $(( (n + div / 2) / div )) "$unit"
    elif [ $((t % 10)) -eq 0 ]; then
        printf -v "$1" '%d%s' $((t / 10)) "$unit"
    else
        printf -v "$1" '%d.%d%s' $((t / 10)) $((t % 10)) "$unit"
    fi
}

GREEN=$'\033[32m'
YELLOW=$'\033[33m'
RED=$'\033[91m'
RESET=$'\033[0m'

input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
    printf '%s\n' "${RED}statusline: jq not found in PATH${RESET}"
    exit 0
fi

IFS=$'\t' read -r MODEL PCT OTOK ITOK < <(
    jq -r '[
        (.model.display_name // "?"),
        (.context_window.used_percentage // 0 | floor),
        (.context_window.total_output_tokens // 0 | floor),
        (.context_window.total_input_tokens // 0 | floor)
    ] | @tsv' <<< "$input" 2>/dev/null
)

# used_percentage is documented as "number | null" (null before the first
# message), and malformed JSON yields empty fields; neither may reach the
# arithmetic below.
MODEL=${MODEL:-?}
is_uint "$PCT"  || PCT=0
is_uint "$OTOK" || OTOK=0
is_uint "$ITOK" || ITOK=0
[ "$PCT" -gt 100 ] && PCT=100
fmt_tokens ITOK "$ITOK"
fmt_tokens OTOK "$OTOK"

if [ "$PCT" -lt 50 ]; then
    PCT_COLOR="$GREEN"
elif [ "$PCT" -lt 80 ]; then
    PCT_COLOR="$YELLOW"
else
    PCT_COLOR="$RED"
fi

OUTPUT="$MODEL | i$ITOK, o$OTOK | ${PCT_COLOR}${PCT}%${RESET}"

# --no-optional-locks keeps this frequently-polled script from racing a real
# git command for index.lock.
if command -v git >/dev/null 2>&1 &&
   [ "$(git --no-optional-locks rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ]; then
    # --show-current needs git 2.22+; fall back for older git, then to a short
    # SHA when detached, then to a marker on an unborn branch.
    BRANCH=$(git --no-optional-locks branch --show-current 2>/dev/null)
    [ -n "$BRANCH" ] || BRANCH=$(git --no-optional-locks rev-parse --abbrev-ref HEAD 2>/dev/null)
    [ "$BRANCH" = "HEAD" ] && BRANCH=$(git --no-optional-locks rev-parse --short HEAD 2>/dev/null)
    [ -n "$BRANCH" ] || BRANCH="(no commits)"

    # BSD wc pads its count with leading spaces; strip all whitespace.
    STAGED=$(git --no-optional-locks diff --cached --numstat 2>/dev/null | wc -l | tr -d '[:space:]')
    MODIFIED=$(git --no-optional-locks diff --numstat 2>/dev/null | wc -l | tr -d '[:space:]')
    is_uint "$STAGED"   || STAGED=0
    is_uint "$MODIFIED" || MODIFIED=0

    GIT_STATUS=""
    [ "$STAGED" -gt 0 ] && GIT_STATUS="${GREEN}+${STAGED}${RESET}"
    [ "$MODIFIED" -gt 0 ] && GIT_STATUS="${GIT_STATUS}${YELLOW}~${MODIFIED}${RESET}"

    OUTPUT="$OUTPUT |⎇  $BRANCH${GIT_STATUS:+ $GIT_STATUS}"
fi

# printf, not echo -e: echo's handling of -e and backslashes varies by shell
# and by the xpg_echo setting, and branch names may contain backslashes.
printf '%s\n' "$OUTPUT"
