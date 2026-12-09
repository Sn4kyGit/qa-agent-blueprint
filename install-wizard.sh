#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

#
# install-wizard.sh — Beautiful interactive installer for QA Agent Blueprint
#
# A Gum-powered TUI wizard that guides you through:
#   1. Harness selection (Claude Code Plugin / Opencode / Hybrid / Integrate)
#   2. Project/Client setup (single or multi-client: free count or clients.txt
#      import; per-mode consequences explained; separate QA-homes per client)
#   3. JIRA configuration (Cloud / Data Center)
#   4. Browser mode (headless / headful)
#   5. Model lanes (opencode/shared only — other modes skip the question)
#   6. Skill profile (integrate only — other modes install all 37 skills)
#
# Extras:
#   - preflight: prerequisite checks with context-aware hints at selection time
#   - state detection: an existing install in the target offers
#     update/repair, uninstall or abort — never a blind re-install
#   - --quick: preset run (plugin/cloud/headless, one project) — only the
#     project key and the final confirmation are asked
#   - optional dry-run preview before anything is written
#   - post-install doctor checklist after the install
#   - --answer-file <f>: reproducible runs from a JSON answers file
#   - --json: machine-readable install-report.json on stdout (human output
#     moves to stderr), also always written into the primary QA home
#   - --lang de|en: UI language (default: de)
#
# Then executes the install with a clean summary.
#
# Usage: ./install-wizard.sh [--target <path>] [--quick] [--project <key[,key]>]
#                           [--answer-file <f>] [--json] [--lang de|en]
#                           [--non-interactive]
#

set -euo pipefail

# ═══════════════════════════════════════════════════════════════════════
# COLORS & STYLING
# ═══════════════════════════════════════════════════════════════════════

if [ -t 1 ]; then
  C_RESET="\033[0m"
  C_BOLD="\033[1m"
  C_DIM="\033[2m"
  C_RED="\033[0;31m"
  C_GREEN="\033[0;32m"
  C_YELLOW="\033[0;33m"
  C_BLUE="\033[0;34m"
  C_MAGENTA="\033[0;35m"
  C_CYAN="\033[0;36m"
  C_WHITE="\033[0;37m"
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_MAGENTA=""; C_CYAN=""; C_WHITE=""
fi

# ═══════════════════════════════════════════════════════════════════════
# LANGUAGE
# ═══════════════════════════════════════════════════════════════════════

LANG_CODE="de"

# t "deutscher Text" "english text" → prints the active language.
t() {
  if [ "$LANG_CODE" = "en" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi
}

# ═══════════════════════════════════════════════════════════════════════
# GUM DETECTION & FALLBACKS
# ═══════════════════════════════════════════════════════════════════════

HAS_GUM=0
if command -v gum >/dev/null 2>&1; then
  HAS_GUM=1
fi

# Fallback for `gum style`: strip the style flags (and their values) and print
# only the text arguments, one per line.
gum_style() {
  if [ "$HAS_GUM" -eq 1 ]; then
    gum style "$@"
    return 0
  fi
  local texts skip_value=0 after_sep=0 arg
  texts=()
  for arg in "$@"; do
    if [ "$after_sep" -eq 1 ]; then
      texts+=("$arg")
      continue
    fi
    if [ "$skip_value" -eq 1 ]; then
      skip_value=0
      continue
    fi
    case "$arg" in
      --) after_sep=1 ;;
      --foreground|--background|--border|--border-background|--border-foreground|--align|--width|--height|--margin|--padding)
        skip_value=1 ;;
      -*) ;; # boolean style flag — no value
      *) texts+=("$arg") ;;
    esac
  done
  if [ "${#texts[@]}" -gt 0 ]; then
    printf '%s\n' "${texts[@]}"
  fi
  return 0
}

# Fallback for `gum choose`: numbered menu on stderr, selected VALUE on stdout
# (callers capture stdout via $() — nothing else may be printed there).
gum_choose() {
  local header="$1"; shift
  if [ "$HAS_GUM" -eq 1 ]; then
    gum choose --header "$header" "$@"
    return 0
  fi
  local opts reply i
  opts=("$@")
  printf '%s\n' "$header" >&2
  i=1
  for reply in "$@"; do
    printf '  %d) %s\n' "$i" "$reply" >&2
    i=$((i + 1))
  done
  while :; do
    printf 'Auswahl [1-%d]: ' "$((i - 1))" >&2
    if ! IFS= read -r reply; then
      printf '\n' >&2
      print_error "$(t "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive oder --answer-file nutzen (siehe --help)." "Input aborted (EOF). For CI/CD use --non-interactive or --answer-file (see --help).")"
      exit 1
    fi
    case "$reply" in
      ''|*[!0-9]*) continue ;;
    esac
    if [ "$reply" -ge 1 ] && [ "$reply" -le "$((i - 1))" ]; then
      printf '%s\n' "${opts[$((reply - 1))]}"
      return 0
    fi
  done
}

# Fallback for `gum input`: prompt on stderr, value on stdout. The placeholder
# is a hint only — empty input stays empty (callers decide defaults/validation).
gum_input() {
  local prompt="$1"; shift
  local placeholder="${1:-}" val=""
  if [ "$HAS_GUM" -eq 1 ]; then
    if [ -n "$placeholder" ]; then
      gum input --prompt "$prompt" --placeholder "$placeholder"
    else
      gum input --prompt "$prompt"
    fi
    return 0
  fi
  if [ -n "$placeholder" ]; then
    printf '%s [%s]: ' "$prompt" "$placeholder" >&2
  else
    printf '%s: ' "$prompt" >&2
  fi
  if ! IFS= read -r val; then
    printf '\n' >&2
    print_error "$(t "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive oder --answer-file nutzen (siehe --help)." "Input aborted (EOF). For CI/CD use --non-interactive or --answer-file (see --help).")"
    exit 1
  fi
  printf '%s\n' "$val"
}

gum_confirm() {
  local prompt="$1" yn=""
  if [ "$HAS_GUM" -eq 1 ]; then
    gum confirm "$prompt"
    return $?
  fi
  printf '%s [y/N]: ' "$prompt" >&2
  if ! IFS= read -r yn; then
    printf '\n' >&2
    print_error "$(t "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive oder --answer-file nutzen (siehe --help)." "Input aborted (EOF). For CI/CD use --non-interactive or --answer-file (see --help).")"
    exit 1
  fi
  case "$yn" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

# Runs a command behind a spinner. Output is hidden while running and printed
# in full when the command fails (a silent failure is worse than no spinner).
gum_spin() {
  local title="$1"; shift
  local log rc
  log="$(mktemp "${TMPDIR:-/tmp}/qa-wizard-spin.XXXXXX")"
  if [ "$HAS_GUM" -eq 1 ]; then
    # $0 carries the log path, "$@" is the command (its first element is the runner).
    if gum spin --title "$title" -- sh -c '"$@" >"$0" 2>&1' "$log" "$@"; then
      rm -f "$log"
      return 0
    else
      rc=$?
    fi
  else
    # No gum: let the output flow live, there is no spinner to hide it behind.
    rm -f "$log"
    printf '%s... ' "$title"
    if "$@"; then
      printf 'done\n'
      return 0
    else
      rc=$?
      printf 'FAIL (exit %s)\n' "$rc"
      return "$rc"
    fi
  fi
  print_error "$title $(t "fehlgeschlagen" "failed") (exit $rc). $(t "Ausgabe:" "Output:")"
  cat "$log"
  rm -f "$log"
  return "$rc"
}

# ═══════════════════════════════════════════════════════════════════════
# GLOBALS
# ══════════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BLUEPRINT_ROOT="$SCRIPT_DIR"
TARGET_DIR="$PWD"
NON_INTERACTIVE=0
QUICK=0
JSON_MODE=0
PROJECT_ARG=""
ANSWER_FILE=""
STEP_NO=0

# Wizard answers. Environment values are honoured (required for
# --non-interactive) and overwritten by the interactive steps. PROJECT_NAMES
# doubles as a comma-separated env string and an internal array, so keep the
# env value separate before building the array.
PROJECT_NAMES_ENV="${PROJECT_NAMES:-}"
PROJECT_NAMES=()
HARNESS_MODE="${HARNESS_MODE:-}"          # plugin | opencode | shared | integrate
PROJECT_COUNT="${PROJECT_COUNT:-1}"       # 1 = single, >1 = multi-client
JIRA_KIND="${JIRA_KIND:-}"                # cloud | datacenter
JIRA_URL="${JIRA_URL:-}"                  # for datacenter
BROWSER_MODE="${BROWSER_MODE:-}"          # headless | headful
MODEL_SETUP="${MODEL_SETUP:-}"            # now | later | skip
MODEL_CHEAP="${MODEL_CHEAP:-}"
MODEL_STANDARD="${MODEL_STANDARD:-}"
MODEL_DEEP="${MODEL_DEEP:-}"
SKILL_PROFILE="${SKILL_PROFILE:-}"        # full | standard | minimal | custom (integrate only)
CUSTOM_SKILLS_EXCLUDE="${CUSTOM_SKILLS_EXCLUDE:-}"
PROJECT_NAME_ANSWER=""

# Target state detection (filled by detect_target_state)
STATE_FOUND=0
STATE_MODE=""       # plugin | opencode | shared | integrate | (empty = unknown)
STATE_LABELS=""

# ═══════════════════════════════════════════════════════════════════════
# HELPERS
# ═══════════════════════════════════════════════════════════════════════

print_header() {
  clear 2>/dev/null || true
  gum_style --foreground 212 --border double --align center --width 70 --margin "1 0" \
    "QA Agent Blueprint Installer" \
    "v$(jq -r .version "$BLUEPRINT_ROOT/.claude-plugin/plugin.json" 2>/dev/null || echo "dev")"
  echo
}

print_step() {
  STEP_NO=$((STEP_NO + 1))
  gum_style --foreground 240 -- "────────────────────────────────────────"
  gum_style --foreground 39 -- "$(t "Schritt" "Step") $STEP_NO: $1"
  echo
}

print_section() {
  gum_style --foreground 240 -- "────────────────────────────────────────"
  gum_style --foreground 39 -- "$1"
  echo
}

print_info() {
  gum_style --foreground 244 -- "$1"
}

print_success() {
  gum_style --foreground 46 -- "✓ $1"
}

print_warning() {
  gum_style --foreground 214 -- "⚠ $1"
}

print_error() {
  gum_style --foreground 196 -- "✗ $1"
}

valid_name() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9._-]+$'
}

# Sets PROJECT_NAME_ANSWER to a non-empty, path-safe project name.
ask_project_name() {
  local label="$1"
  PROJECT_NAME_ANSWER=""
  while :; do
    PROJECT_NAME_ANSWER="$(gum_input "$label" "SHOP")"
    if [ -z "$PROJECT_NAME_ANSWER" ]; then
      print_warning "$(t "Name darf nicht leer sein." "Name must not be empty.")"
    elif ! valid_name "$PROJECT_NAME_ANSWER"; then
      print_warning "$(t "Ungültige Zeichen in '$PROJECT_NAME_ANSWER' (erlaubt: A-Z a-z 0-9 . _ -)." "Invalid characters in '$PROJECT_NAME_ANSWER' (allowed: A-Z a-z 0-9 . _ -).")"
    else
      return 0
    fi
  done
}

# The primary target: the single target, or the first client's QA home.
primary_target() {
  if [ "$PROJECT_COUNT" -gt 1 ] && [ "$HARNESS_MODE" != "plugin" ]; then
    printf '%s' "$TARGET_DIR/qa-home-${PROJECT_NAMES[0]}"
  else
    printf '%s' "$TARGET_DIR"
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# PREFLIGHT & STATE DETECTION
# ═══════════════════════════════════════════════════════════════════════

check_cmd() {
  local cmd="$1" hint="$2"
  if command -v "$cmd" >/dev/null 2>&1; then
    print_success "$cmd $(t "verfügbar" "available")"
  else
    print_warning "$cmd $(t "fehlt" "missing") — $hint"
  fi
}

# Advisory prerequisite report (install.sh enforces; this gives early feedback).
preflight() {
  print_section "$(t "Preflight" "Preflight")"
  check_cmd node "$(t "Node.js ≥ 18 installieren (brew install node)" "install Node.js ≥ 18 (brew install node)")"
  check_cmd git "$(t "wird für Plugin-Updates benötigt (brew install git)" "needed for plugin updates (brew install git)")"
  check_cmd python3 "$(t "install.sh braucht python3 für Template-Merges" "install.sh needs python3 for template merges")"
  check_cmd jq "$(t "nur kosmetisch (Versionslabel im Wizard)" "cosmetic only (version label in the wizard)")"
  command -v gum >/dev/null 2>&1 || print_info "$(t "gum fehlt — schlichte Menüs statt TUI (voll funktionsfähig)" "gum missing — plain menus instead of the TUI (fully functional)")"
  echo
}

# Fills STATE_FOUND / STATE_MODE / STATE_LABELS from the target directory.
detect_target_state() {
  STATE_FOUND=0
  STATE_MODE=""
  STATE_LABELS=""
  local has_qa=0 has_opencode=0 has_plugin=0 has_integrate=0

  [ -f "$TARGET_DIR/.qa-home" ] && has_qa=1
  [ -d "$TARGET_DIR/.opencode" ] && has_opencode=1
  if [ -f "$TARGET_DIR/.claude/settings.json" ] && \
     grep -q '"qa-agent-blueprint@qa-agent-blueprint-marketplace"[[:space:]]*:[[:space:]]*true' "$TARGET_DIR/.claude/settings.json" 2>/dev/null; then
    has_plugin=1
  fi
  if [ -d "$TARGET_DIR/.claude/skills" ] && [ ! -L "$TARGET_DIR/.claude" ]; then
    has_integrate=1
  fi

  if [ "$has_plugin" -eq 1 ] && [ "$has_opencode" -eq 1 ]; then STATE_MODE="shared"
  elif [ "$has_plugin" -eq 1 ]; then STATE_MODE="plugin"
  elif [ "$has_opencode" -eq 1 ]; then STATE_MODE="opencode"
  elif [ "$has_integrate" -eq 1 ]; then STATE_MODE="integrate"
  fi

  [ "$has_qa" -eq 1 ] && STATE_LABELS="$STATE_LABELS, $(t "QA-Home (.qa-home)" "QA home (.qa-home)")"
  [ "$has_opencode" -eq 1 ] && STATE_LABELS="$STATE_LABELS, $(t "opencode-Surface (.opencode)" "opencode surface (.opencode)")"
  [ "$has_plugin" -eq 1 ] && STATE_LABELS="$STATE_LABELS, $(t "Plugin aktiv (settings.json)" "plugin enabled (settings.json)")"
  [ "$has_integrate" -eq 1 ] && STATE_LABELS="$STATE_LABELS, $(t "integrierte Dateien (.claude/skills)" "integrated files (.claude/skills)")"

  if [ -n "$STATE_LABELS" ]; then
    STATE_FOUND=1
    STATE_LABELS="${STATE_LABELS#, }"
  fi
}

# Interactive decision for an existing install: never reinstall blindly.
step_existing() {
  print_step "$(t "Bestehende Installation erkannt" "Existing installation found")"
  print_warning "$(t "In $TARGET_DIR ist bereits installiert:" "Already installed in $TARGET_DIR:") $STATE_LABELS"
  [ -n "$STATE_MODE" ] && print_info "$(t "Erkannter Modus:" "Detected mode:") $STATE_MODE"
  echo

  local choice
  choice=$(gum_choose "$(t "Was möchtest du tun?" "What do you want to do?")" \
    "$(t "🔄  Update / Reparieren — Wizard läuft weiter, die Installation wird aktualisiert (idempotent)" "🔄  Update / repair — the wizard continues, the install is refreshed (idempotent)")" \
    "$(t "🗑  Deinstallieren      — bestehende Installation entfernen" "🗑  Uninstall            — remove the existing installation")" \
    "$(t "✖  Abbrechen           — nichts ändern" "✖  Abort               — change nothing")")

  case "$choice" in
    *Update*) print_info "$(t "Update-Modus — bestehende Dateien werden respektiert (SKIPPED/identisch)." "Update mode — existing files are respected (skipped/identical).")" ;;
    *Deinstallieren*|*Uninstall*)
      if [ "$STATE_MODE" = "plugin" ] || [ -z "$STATE_MODE" ]; then
        print_info "$(t "Plugin-Deinstallation:" "Plugin uninstall:")"
        print_info "  claude plugin uninstall qa-agent-blueprint"
        print_info "  claude plugin marketplace remove qa-agent-blueprint-marketplace"
        if gum_confirm "$(t "Jetzt ausführen?" "Run now?")"; then
          command -v claude >/dev/null 2>&1 && {
            claude plugin uninstall qa-agent-blueprint || true
            claude plugin marketplace remove qa-agent-blueprint-marketplace || true
          }
        fi
      else
        gum_spin "$(t "Deinstalliere" "Uninstalling") ($STATE_MODE)..." \
          bash "$BLUEPRINT_ROOT/install.sh" --uninstall --mode "$STATE_MODE" --target "$TARGET_DIR" --yes
      fi
      print_success "$(t "Deinstallation abgeschlossen." "Uninstall complete.")"
      exit 0
      ;;
    *) print_warning "$(t "Abgebrochen." "Aborted.")"; exit 0 ;;
  esac
  echo
}

# Context-aware hints once the harness choice is known (advisory, not blocking).
context_warnings() {
  case "$HARNESS_MODE" in
    plugin|shared)
      command -v claude >/dev/null 2>&1 || \
        print_warning "$(t "claude CLI fehlt — für '$HARNESS_MODE' nötig: npm install -g @anthropic-ai/claude-code" "claude CLI missing — required for '$HARNESS_MODE': npm install -g @anthropic-ai/claude-code")"
      ;;
  esac
  case "$HARNESS_MODE" in
    opencode|shared)
      command -v opencode >/dev/null 2>&1 || \
        print_warning "$(t "opencode CLI fehlt — für '$HARNESS_MODE' nötig: npm install -g opencode-ai" "opencode CLI missing — required for '$HARNESS_MODE': npm install -g opencode-ai")"
      ;;
  esac
  if [ "$JIRA_KIND" = "datacenter" ] && ! command -v uv >/dev/null 2>&1; then
    print_warning "$(t "uv fehlt — der Data-Center-JIRA-Connector braucht uvx (brew install uv)" "uv missing — the Data Center JIRA connector needs uvx (brew install uv)")"
  fi
  if [ "$STATE_FOUND" -eq 1 ] && { [ "$STATE_MODE" = "shared" ] || [ "$STATE_MODE" = "opencode" ]; } && \
     { [ "$HARNESS_MODE" = "plugin" ] || [ "$HARNESS_MODE" = "shared" ]; } && [ "$STATE_MODE" != "$HARNESS_MODE" ]; then
    print_warning "$(t "Moduswechsel erkannt ($STATE_MODE → $HARNESS_MODE): bestehende Symlinks können zu doppelter Skill-Registrierung führen. Vorher ggf. deinstallieren." "Mode switch detected ($STATE_MODE → $HARNESS_MODE): existing symlinks can cause double skill registration. Uninstall first if unsure.")"
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# WIZARD STEPS
# ═══════════════════════════════════════════════════════════════════════

step_harness() {
  print_step "$(t "Harness auswählen" "Choose the harness")"

  gum_style --foreground 39 -- "$(t "Wie möchtest du das Blueprint nutzen?" "How do you want to use the blueprint?")"
  echo

  local choice
  choice=$(gum_choose "$(t "Harness wählen:" "Choose harness:")" \
    "$(t "🔌  Claude Code Plugin   — Installation via 'claude plugin', alles im Plugin-Registry" "🔌  Claude Code Plugin   — installed via 'claude plugin', everything in the plugin registry")" \
    "$(t "🐚  Opencode (native)    — Modell-agnostisch, läuft mit deiner ~/.opencode Konfiguration" "🐚  Opencode (native)    — model-agnostic, runs with your ~/.opencode setup")" \
    "$(t "🔄  Hybrid / Shared      — Beide Harnesses parallel, ein QA-Home, geteilte Learnings" "🔄  Hybrid / Shared      — both harnesses in parallel, one QA home, shared learnings")" \
    "$(t "📎  Integrate (Expert)   — .claude/ wird ins Ziel-Repo kopiert; einziger Modus mit Skill-Profilen" "📎  Integrate (Expert)   — .claude/ is copied into the target repo; the only mode with skill profiles")")

  case "$choice" in
    *Claude\ Code\ Plugin*) HARNESS_MODE="plugin" ;;
    *Opencode*) HARNESS_MODE="opencode" ;;
    *Hybrid*) HARNESS_MODE="shared" ;;
    *Integrate*) HARNESS_MODE="integrate" ;;
  esac

  print_success "$(t "Harness:" "Harness:") $choice"
  echo
}

step_projects() {
  print_step "$(t "Projekt / Client Setup" "Project / client setup")"

  # Per-mode consequences — what multi-client actually means here.
  case "$HARNESS_MODE" in
    plugin)
      print_info "$(t "Plugin-Modus: Jeder Client lebt in seinem EIGENEN Repo mit eigenem QA-Home." "Plugin mode: every client lives in its OWN repo with its own QA home.")"
      print_info "$(t "Für weitere Clients diesen Wizard dort separat ausführen — dieses Setup installiert nur ins Ziel:" "Run this wizard separately in each client repo — this setup only installs into:") $TARGET_DIR"
      ;;
    *)
      print_info "$(t "$HARNESS_MODE-Modus: Für jeden Client entsteht ein eigenes QA-Home-Unterverzeichnis" "$HARNESS_MODE mode: every client gets its own QA home subdirectory")"
      print_info "  $TARGET_DIR/qa-home-<KEY>/ — $(t "getrenntes projects/, memory/, evidence/ — kein Knowledge-Leak." "separate projects/, memory/, evidence/ — no knowledge leak.")"
      print_info "$(t "Sessions bitte in diesen Verzeichnissen starten (QA-Home-Auflösung per Walk-up)." "Start sessions inside those directories (QA home resolution walks up).")"
      ;;
  esac
  echo

  local choice
  choice=$(gum_choose "$(t "Wie viele Projekte/Clients?" "How many projects/clients?")" \
    "$(t "1  — Einzelnes Projekt (ein QA-Home, alles gemeinsam)" "1  — Single project (one QA home, everything shared)")" \
    "$(t "2+ — Mehrere Clients (Anzahl und Namen angeben)" "2+ — Several clients (specify count and names)")" \
    "$(t "📄 Aus Datei importieren — eine Zeile pro Client-Key (Kommentare mit #)" "📄  Import from file — one client key per line (comments with #)")")

  case "$choice" in
    1\ *)
      PROJECT_COUNT=1
      ask_project_name "$(t "Projekt-Key (JIRA Project Key, z.B. SHOP):" "Project key (JIRA project key, e.g. SHOP):")"
      PROJECT_NAMES=("$PROJECT_NAME_ANSWER")
      ;;
    2+*)
      local n=""
      while :; do
        n="$(gum_input "$(t "Anzahl der Clients (2-20):" "Number of clients (2-20):")" "2")"
        case "$n" in
          ''|*[!0-9]*) print_warning "$(t "Bitte eine Zahl zwischen 2 und 20." "Please enter a number between 2 and 20.")" ;;
          *) if [ "$n" -ge 2 ] && [ "$n" -le 20 ]; then break; fi
             print_warning "$(t "Bitte eine Zahl zwischen 2 und 20." "Please enter a number between 2 and 20.")" ;;
        esac
      done
      PROJECT_COUNT="$n"
      local i
      for i in $(seq 1 "$PROJECT_COUNT"); do
        ask_project_name "$(t "Name/Key für Projekt $i (z.B. SHOP, ACME, CLIENT-X):" "Name/key for project $i (e.g. SHOP, ACME, CLIENT-X):")"
        PROJECT_NAMES+=("$PROJECT_NAME_ANSWER")
      done
      ;;
    *)
      local path="" line lineno=0
      path="$(gum_input "$(t "Pfad zur Datei:" "Path to file:")" "clients.txt")"
      if [ ! -f "$path" ]; then
        print_error "$(t "Datei nicht gefunden:" "File not found:") $path"
        exit 1
      fi
      while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        line="$(printf '%s' "$line" | tr -d '[:space:]')"
        case "$line" in ''|\#*) continue ;; esac
        if ! valid_name "$line"; then
          print_error "$(t "Zeile $lineno ungültig:" "Line $lineno invalid:") '$line'"
          exit 1
        fi
        PROJECT_NAMES+=("$line")
      done < "$path"
      if [ "${#PROJECT_NAMES[@]}" -eq 0 ]; then
        print_error "$(t "Keine Client-Keys in" "No client keys in") $path"
        exit 1
      fi
      PROJECT_COUNT=${#PROJECT_NAMES[@]}
      ;;
  esac

  print_success "$(t "Projekte:" "Projects:") ${PROJECT_NAMES[*]}"
  echo
}

step_jira() {
  print_step "$(t "JIRA Konfiguration" "JIRA configuration")"

  local choice
  choice=$(gum_choose "$(t "Wo läuft euer JIRA?" "Where does your JIRA run?")" \
    "$(t "☁️  Atlassian Cloud        — OAuth via /mcp, nichts weiter zu tun" "☁️  Atlassian Cloud        — OAuth via /mcp, nothing else to do")" \
    "$(t "🏢  Self-Hosted (Data Center) — PAT im macOS Keychain, URL erforderlich" "🏢  Self-Hosted (Data Center) — PAT in the macOS keychain, URL required")")

  case "$choice" in
    *Cloud*) JIRA_KIND="cloud" ;;
    *Data\ Center*) JIRA_KIND="datacenter" ;;
  esac

  if [ "$JIRA_KIND" = "datacenter" ]; then
    while :; do
      JIRA_URL="$(gum_input "$(t "JIRA Base URL (z.B. https://jira.firma.tld):" "JIRA base URL (e.g. https://jira.company.tld):")" "https://jira.example.com")"
      case "$JIRA_URL" in
        http://*|https://*) break ;;
        *) print_warning "$(t "URL muss mit http:// oder https:// beginnen." "URL must start with http:// or https://.")" ;;
      esac
    done
    print_success "$(t "JIRA: Data Center @" "JIRA: Data Center @") $JIRA_URL"
    echo
    print_info "$(t "PAT wird später im Keychain gespeichert: security add-generic-password -s JIRA_PAT_<host> -a jira -w" "The PAT goes into the keychain later: security add-generic-password -s JIRA_PAT_<host> -a jira -w")"
  else
    JIRA_URL=""
    print_success "$(t "JIRA: Atlassian Cloud (OAuth)" "JIRA: Atlassian Cloud (OAuth)")"
  fi
  echo
}

step_browser() {
  print_step "$(t "Browser Modus" "Browser mode")"

  local choice
  choice=$(gum_choose "$(t "Soll der Browser sichtbar sein?" "Should the browser be visible?")" \
    "$(t "👁️  Headful (sichtbar)   — Du siehst, was der Agent tut, gut für Debugging" "👁️  Headful (visible)    — you see what the agent does, great for debugging")" \
    "$(t "🤖  Headless (unsichtbar) — Standard, Pflicht für CI/Unattended Runs" "🤖  Headless (invisible) — default, required for CI/unattended runs")")

  case "$choice" in
    *Headful*) BROWSER_MODE="headful" ;;
    *Headless*) BROWSER_MODE="headless" ;;
  esac

  print_success "$(t "Browser:" "Browser:") $choice"
  echo
}

step_models() {
  # Only opencode/shared write model config — asking elsewhere is noise.
  if [ "$HARNESS_MODE" != "opencode" ] && [ "$HARNESS_MODE" != "shared" ]; then
    MODEL_SETUP="skip"
    print_info "$(t "Model-Lanes: bei Claude Code / Integrate wird nur das Haiku/Sonnet/Opus-Mapping erklärt, nichts geschrieben — Schritt übersprungen." "Model lanes: Claude Code / Integrate only explain the haiku/sonnet/opus mapping, nothing is written — step skipped.")"
    echo
    return 0
  fi

  print_step "$(t "Model Lanes (optional)" "Model lanes (optional)")"
  print_info "$(t "Für Opencode werden die Modelle in opencode.json gespeichert (cheap/standard/deep)." "For opencode the models are stored in opencode.json (cheap/standard/deep).")"

  if ! gum_confirm "$(t "Model-Lanes für cheap/standard/deep jetzt konfigurieren?" "Configure model lanes for cheap/standard/deep now?")"; then
    MODEL_SETUP="skip"
    print_info "$(t "Model-Setup übersprungen — kannst du später mit /model-setup nachholen" "Model setup skipped — you can run /model-setup later")"
    echo
    return 0
  fi

  local cheap="" standard="" deep=""
  cheap="$(gum_input "$(t "Cheap Lane (z.B. anthropic/claude-3-5-haiku):" "Cheap lane (e.g. anthropic/claude-3-5-haiku):")" "")"
  standard="$(gum_input "$(t "Standard Lane (z.B. anthropic/claude-3-5-sonnet):" "Standard lane (e.g. anthropic/claude-3-5-sonnet):")" "")"
  deep="$(gum_input "$(t "Deep Lane (z.B. anthropic/claude-3-5-opus):" "Deep lane (e.g. anthropic/claude-3-5-opus):")" "")"

  if [ -z "$cheap" ] || [ -z "$standard" ] || [ -z "$deep" ]; then
    MODEL_SETUP="skip"
    MODEL_CHEAP=""; MODEL_STANDARD=""; MODEL_DEEP=""
    print_warning "$(t "Nicht alle drei Lanes gesetzt — Model-Setup wird übersprungen (kein Override, deine ~/.opencode Wahl gilt)." "Not all three lanes set — model setup is skipped (no override, your ~/.opencode choice applies).")"
  else
    MODEL_SETUP="now"
    MODEL_CHEAP="$cheap"
    MODEL_STANDARD="$standard"
    MODEL_DEEP="$deep"
  fi

  print_success "$(t "Model-Setup:" "Model setup:") $MODEL_SETUP"
  echo
}

step_skills() {
  print_step "$(t "Skill Profil (optional)" "Skill profile (optional)")"

  # Skill profiles filter what gets COPIED — that is integrate mode only.
  # plugin/opencode/shared ship or link all skills (v1), so asking here would
  # promise something install.sh silently ignores.
  if [ "$HARNESS_MODE" != "integrate" ]; then
    SKILL_PROFILE="full"
    print_info "$(t "Skill-Profile greifen erst bei integrate-Installationen — hier werden alle 37 Skills installiert." "Skill profiles only apply to integrate installs — all 37 skills are installed here.")"
    print_info "$(t "Nach dem Setup kannst du mit /skill-review ein Profil prüfen lassen." "After setup you can review a profile with /skill-review.")"
    echo
    return 0
  fi

  if ! gum_confirm "$(t "Skill-Profil auswählen? (Default: full = alle 37 Skills)" "Choose a skill profile? (default: full = all 37 skills)")"; then
    SKILL_PROFILE="full"
    print_info "$(t "Volles Profil (alle Skills) wird installiert" "Full profile (all skills) will be installed")"
    echo
    return 0
  fi

  local choice
  choice=$(gum_choose "$(t "Welches Profil?" "Which profile?")" \
    "$(t "📦  Full        — Alle 37 Skills (Default, maximum coverage)" "📦  Full        — all 37 skills (default, maximum coverage)")" \
    "$(t "📋  Standard    — Kern-Skills für Ticket-Testing + Reporting (~20 Skills)" "📋  Standard    — core skills for ticket testing + reporting (~20 skills)")" \
    "$(t "🔧  Minimal     — Nur das Nötigste für test-ticket + report-to-jira (~10 Skills)" "🔧  Minimal     — the bare minimum for test-ticket + report-to-jira (~10 skills)")" \
    "$(t "✂️  Custom      — Eigene Ausschluss-Liste definieren" "✂️  Custom      — define your own exclusion list")")

  case "$choice" in
    *Full*) SKILL_PROFILE="full" ;;
    *Standard*) SKILL_PROFILE="standard" ;;
    *Minimal*) SKILL_PROFILE="minimal" ;;
    *Custom*) SKILL_PROFILE="custom" ;;
  esac

  if [ "$SKILL_PROFILE" = "custom" ]; then
    CUSTOM_SKILLS_EXCLUDE=""
    while :; do
      CUSTOM_SKILLS_EXCLUDE="$(gum_input "$(t "Skills zum Ausschließen (kommagetrennt, z.B. visual-testing,security-testing):" "Skills to exclude (comma-separated, e.g. visual-testing,security-testing):")" "")"
      if [ -n "$CUSTOM_SKILLS_EXCLUDE" ]; then
        break
      fi
      print_warning "$(t "Mindestens einen Skill angeben." "Name at least one skill.")"
    done
  fi

  print_success "$(t "Skill-Profil:" "Skill profile:") $SKILL_PROFILE"
  echo
}

# ═══════════════════════════════════════════════════════════════════════
# VALIDATION (interactive answers AND non-interactive env contract)
# ═══════════════════════════════════════════════════════════════════════

validate_answers() {
  local ok=1 n

  case "$HARNESS_MODE" in
    plugin|opencode|shared|integrate) ;;
    *) print_error "HARNESS_MODE $(t "muss plugin|opencode|shared|integrate sein" "must be plugin|opencode|shared|integrate") ($(t "ist" "is"): '${HARNESS_MODE:-}')"; ok=0 ;;
  esac
  case "$JIRA_KIND" in
    cloud|datacenter) ;;
    *) print_error "JIRA_KIND $(t "muss cloud|datacenter sein" "must be cloud|datacenter") ($(t "ist" "is"): '${JIRA_KIND:-}')"; ok=0 ;;
  esac
  if [ "$JIRA_KIND" = "datacenter" ]; then
    case "$JIRA_URL" in
      http://*|https://*) ;;
      *) print_error "JIRA_URL $(t "muss mit http:// oder https:// beginnen" "must start with http:// or https://") ($(t "ist" "is"): '${JIRA_URL:-}')"; ok=0 ;;
    esac
  fi
  case "$BROWSER_MODE" in
    headless|headful) ;;
    *) print_error "BROWSER_MODE $(t "muss headless|headful sein" "must be headless|headful") ($(t "ist" "is"): '${BROWSER_MODE:-}')"; ok=0 ;;
  esac
  case "$MODEL_SETUP" in
    now|later|skip) ;;
    *) print_error "MODEL_SETUP $(t "muss now|later|skip sein" "must be now|later|skip") ($(t "ist" "is"): '${MODEL_SETUP:-}')"; ok=0 ;;
  esac
  if [ "$MODEL_SETUP" = "now" ] && { [ "$HARNESS_MODE" = "opencode" ] || [ "$HARNESS_MODE" = "shared" ]; }; then
    if [ -z "$MODEL_CHEAP" ] || [ -z "$MODEL_STANDARD" ] || [ -z "$MODEL_DEEP" ]; then
      print_error "MODEL_SETUP=now $(t "braucht für opencode/shared MODEL_CHEAP, MODEL_STANDARD und MODEL_DEEP (provider/modell)." "needs MODEL_CHEAP, MODEL_STANDARD and MODEL_DEEP for opencode/shared (provider/model).")"
      ok=0
    fi
  fi
  case "$SKILL_PROFILE" in
    full|standard|minimal|custom) ;;
    *) print_error "SKILL_PROFILE $(t "muss full|standard|minimal|custom sein" "must be full|standard|minimal|custom") ($(t "ist" "is"): '${SKILL_PROFILE:-}')"; ok=0 ;;
  esac
  if [ "$SKILL_PROFILE" = "custom" ] && [ -z "$CUSTOM_SKILLS_EXCLUDE" ]; then
    print_error "SKILL_PROFILE=custom $(t "braucht SKILLS_EXCLUDE (kommagetrennte Skill-Liste)." "needs SKILLS_EXCLUDE (comma-separated skill list).")"
    ok=0
  fi
  if [ "$HARNESS_MODE" != "integrate" ] && [ "$SKILL_PROFILE" != "full" ]; then
    print_warning "SKILL_PROFILE='$SKILL_PROFILE' $(t "greift nur bei --mode integrate und wird in '$HARNESS_MODE' ignoriert." "only applies to --mode integrate and is ignored in '$HARNESS_MODE'.")"
  fi

  if [ "${#PROJECT_NAMES[@]}" -eq 0 ]; then
    print_error "$(t "Keine Projektnamen vorhanden (PROJECT_NAMES=\"SHOP,ACME\" setzen)." "No project names (set PROJECT_NAMES=\"SHOP,ACME\").")"
    ok=0
  else
    for n in "${PROJECT_NAMES[@]}"; do
      if [ -z "$n" ]; then
        print_error "$(t "Projektname darf nicht leer sein." "Project name must not be empty.")"
        ok=0
      elif ! valid_name "$n"; then
        print_error "$(t "Projektname '$n' enthält ungültige Zeichen (erlaubt: A-Z a-z 0-9 . _ -)." "Project name '$n' contains invalid characters (allowed: A-Z a-z 0-9 . _ -).")"
        ok=0
      fi
    done
  fi

  [ "$ok" -eq 1 ] || exit 1
}

# ═══════════════════════════════════════════════════════════════════════
# SUMMARY & CONFIRMATION
# ═══════════════════════════════════════════════════════════════════════

show_summary() {
  print_section "$(t "Zusammenfassung" "Summary")"

  gum_style --border rounded --padding "1 2" --margin "1 0" --width 70 \
    "$(cat <<EOF
${C_BOLD}Harness:${C_RESET}        $HARNESS_MODE
${C_BOLD}Target:${C_RESET}         $TARGET_DIR
${C_BOLD}Projekte:${C_RESET}       ${PROJECT_COUNT} (${PROJECT_NAMES[*]})
${C_BOLD}JIRA:${C_RESET}           $JIRA_KIND${JIRA_URL:+ @ $JIRA_URL}
${C_BOLD}Browser:${C_RESET}        $BROWSER_MODE
${C_BOLD}Model Setup:${C_RESET}    $MODEL_SETUP${MODEL_CHEAP:+ | cheap=$MODEL_CHEAP}${MODEL_STANDARD:+ | standard=$MODEL_STANDARD}${MODEL_DEEP:+ | deep=$MODEL_DEEP}
${C_BOLD}Skill Profil:${C_RESET}   $SKILL_PROFILE${CUSTOM_SKILLS_EXCLUDE:+ | exclude=$CUSTOM_SKILLS_EXCLUDE}
EOF
)"
  echo
}

confirm_install() {
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    return 0
  fi
  gum_confirm "$(t "Installation so ausführen?" "Run the installation like this?")"
}

# Optional dry-run preview: show what would be written before confirming.
preview_changes() {
  if [ "$NON_INTERACTIVE" -eq 1 ] || [ "$QUICK" -eq 1 ]; then
    return 0
  fi
  if ! gum_confirm "$(t "Vorschau der Änderungen ansehen (dry-run)?" "Preview the changes (dry-run)?")"; then
    return 0
  fi
  local preview_target
  preview_target="$(primary_target)"
  if [ "$preview_target" != "$TARGET_DIR" ]; then
    mkdir -p "$preview_target"
    print_info "$(t "Vorschau für den ersten Client:" "Preview for the first client:") $preview_target"
  else
    print_info "$(t "Vorschau für:" "Preview for:") $preview_target"
  fi
  echo
  local args=()
  while IFS= read -r line; do
    args+=("$line")
  done < <(build_install_args "$preview_target")
  bash "$BLUEPRINT_ROOT/install.sh" --dry-run "${args[@]}" || true
  echo
}

# Green/red checklist right after the install (full check: qa-blueprint doctor).
post_install_doctor() {
  print_section "$(t "Nach-Install-Check" "Post-install check")"
  local check_dir
  check_dir="$(primary_target)"
  if [ -f "$check_dir/.qa-home" ]; then
    print_success "$(t ".qa-home Marker gesetzt" ".qa-home marker set") ($check_dir)"
  else
    print_warning "$(t ".qa-home Marker fehlt in" ".qa-home marker missing in") $check_dir"
  fi
  if [ -d "$check_dir/.opencode" ] || [ -d "$check_dir/.claude" ]; then
    print_success "$(t "Surface vorhanden (.opencode/.claude)" "Surface present (.opencode/.claude)")"
  else
    print_warning "$(t "Keine Surface (.opencode/.claude) gefunden" "No surface (.opencode/.claude) found")"
  fi
  case "$HARNESS_MODE" in
    plugin|shared)
      if [ -f "$check_dir/.claude/settings.json" ] && \
         grep -q '"qa-agent-blueprint@qa-agent-blueprint-marketplace"[[:space:]]*:[[:space:]]*true' "$check_dir/.claude/settings.json" 2>/dev/null; then
        print_success "$(t "Plugin in settings.json aktiv" "Plugin active in settings.json")"
      else
        print_warning "$(t "Plugin-Key nicht in settings.json gefunden" "Plugin key not found in settings.json")"
      fi
      ;;
  esac
  print_info "$(t "Voll-Check jederzeit:" "Full check anytime:") npx qa-agent-blueprint doctor --target $check_dir"
  echo
}

# ═══════════════════════════════════════════════════════════════════════
# INSTALL REPORT (machine-readable; also the --json output)
# ═══════════════════════════════════════════════════════════════════════

write_report() {
  local out
  out="$(primary_target)/install-report.json"
  if ! command -v python3 >/dev/null 2>&1; then
    print_warning "$(t "python3 fehlt — install-report.json nicht geschrieben." "python3 missing — install-report.json not written.")"
    return 0
  fi
  mkdir -p "$(dirname "$out")" 2>/dev/null || true
  REPORT_VERSION="$(jq -r .version "$BLUEPRINT_ROOT/.claude-plugin/plugin.json" 2>/dev/null || echo dev)" \
  REPORT_MODE="$HARNESS_MODE" REPORT_TARGET="$TARGET_DIR" REPORT_PRIMARY="$out" \
  REPORT_PROJECTS="${PROJECT_NAMES[*]}" REPORT_COUNT="$PROJECT_COUNT" \
  REPORT_JIRA_KIND="$JIRA_KIND" REPORT_JIRA_URL="$JIRA_URL" \
  REPORT_BROWSER="$BROWSER_MODE" REPORT_MODEL_SETUP="$MODEL_SETUP" \
  REPORT_MODEL_CHEAP="$MODEL_CHEAP" REPORT_MODEL_STANDARD="$MODEL_STANDARD" REPORT_MODEL_DEEP="$MODEL_DEEP" \
  REPORT_SKILL_PROFILE="$SKILL_PROFILE" REPORT_SKILLS_EXCLUDE="$CUSTOM_SKILLS_EXCLUDE" \
  REPORT_QUICK="$QUICK" REPORT_STATE_FOUND="$STATE_FOUND" REPORT_STATE_MODE="$STATE_MODE" \
  python3 - "$out" <<'PY'
import datetime, json, os, sys

def env(name, default=""):
    return os.environ.get(name, default)

report = {
    "schema": 1,
    "generated": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    "wizard_version": env("REPORT_VERSION", "dev"),
    "mode": env("REPORT_MODE"),
    "target": env("REPORT_TARGET"),
    "projects": env("REPORT_PROJECTS").split() if env("REPORT_PROJECTS") else [],
    "project_count": int(env("REPORT_COUNT", "1")),
    "jira": {"kind": env("REPORT_JIRA_KIND"), "url": env("REPORT_JIRA_URL")},
    "browser": env("REPORT_BROWSER"),
    "model_setup": env("REPORT_MODEL_SETUP"),
    "models": {
        "cheap": env("REPORT_MODEL_CHEAP"),
        "standard": env("REPORT_MODEL_STANDARD"),
        "deep": env("REPORT_MODEL_DEEP"),
    },
    "skill_profile": env("REPORT_SKILL_PROFILE"),
    "skills_exclude": env("REPORT_SKILLS_EXCLUDE"),
    "quick": env("REPORT_QUICK", "0") == "1",
    "existing_install": {
        "found": env("REPORT_STATE_FOUND", "0") == "1",
        "mode": env("REPORT_STATE_MODE"),
    },
}
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump(report, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PY
  print_info "$(t "Install-Report:" "Install report:") $out"
}

# ═══════════════════════════════════════════════════════════════════════
# EXECUTION
# ═══════════════════════════════════════════════════════════════════════

build_install_args() {
  local target="${1:-$TARGET_DIR}"
  local args=("--target" "$target")

  case "$HARNESS_MODE" in
    plugin) args+=("--mode" "plugin") ;;
    opencode) args+=("--mode" "opencode") ;;
    shared) args+=("--mode" "shared") ;;
    integrate) args+=("--mode" "integrate") ;;
  esac

  if [ "$JIRA_KIND" = "datacenter" ]; then
    args+=("--jira" "datacenter" "--jira-url" "$JIRA_URL")
  else
    args+=("--jira" "cloud")
  fi

  args+=("--browser" "$BROWSER_MODE")
  args+=("--model-setup" "$MODEL_SETUP")

  if [ "$MODEL_SETUP" = "now" ]; then
    if [ -n "$MODEL_CHEAP" ]; then args+=("--cheap" "$MODEL_CHEAP"); fi
    if [ -n "$MODEL_STANDARD" ]; then args+=("--standard" "$MODEL_STANDARD"); fi
    if [ -n "$MODEL_DEEP" ]; then args+=("--deep" "$MODEL_DEEP"); fi
  fi

  # Skill profiles filter copied skills — integrate mode only. Passing the
  # flags elsewhere makes install.sh warn and ignore them (v1).
  if [ "$HARNESS_MODE" = "integrate" ] && [ "$SKILL_PROFILE" != "full" ]; then
    args+=("--skill-profile" "$SKILL_PROFILE")
    if [ -n "$CUSTOM_SKILLS_EXCLUDE" ]; then
      args+=("--skills-exclude" "$CUSTOM_SKILLS_EXCLUDE")
    fi
  fi

  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    args+=("--yes")
  fi

  printf '%s\n' "${args[@]}"
}

run_install_one() {
  local target="$1" label="$2"
  local install_args=()
  while IFS= read -r line; do
    install_args+=("$line")
  done < <(build_install_args "$target")

  gum_spin "$(t "Installiere" "Installing") $label..." \
    bash "$BLUEPRINT_ROOT/install.sh" "${install_args[@]}"
}

run_install() {
  print_section "$(t "Installation" "Installation")"

  if [ "$PROJECT_COUNT" -eq 1 ]; then
    run_install_one "$TARGET_DIR" "$(t "QA Agent Blueprint" "QA Agent Blueprint")"
  else
    # Multi-client: explain the proper workflow
    print_warning "$(t "Multi-Client Setup: Jeder Client braucht sein eigenes QA-Home (getrenntes projects/, memory/, evidence/)." "Multi-client setup: every client needs its own QA home (separate projects/, memory/, evidence/).")"
    print_info "$(t "Der Blueprint trennt Knowledge strikt nach Client-Grenzen — kein Leak möglich." "The blueprint separates knowledge strictly by client boundary — no leak possible.")"
    echo

    if [ "$HARNESS_MODE" = "plugin" ]; then
      print_info "$(t "Plugin-Modus: Führe den Wizard in JEDEM Client-Projekt-Repo separat aus." "Plugin mode: run the wizard separately in EVERY client project repo.")"
      echo
      local project
      for project in "${PROJECT_NAMES[@]}"; do
        print_info "  $(t "Client" "Client") $project:"
        print_info "    cd /path/to/$project-repo && $0 --target ."
      done
      echo

      # Run once for the current target (user is likely in one of the client repos)
      run_install_one "$TARGET_DIR" "$(t "QA Agent Blueprint (aktuelles Verzeichnis)" "QA Agent Blueprint (current directory)")"
    else
      # Opencode/Shared/Integrate: separate QA homes in subdirectories
      local project client_dir
      for project in "${PROJECT_NAMES[@]}"; do
        client_dir="$TARGET_DIR/qa-home-$project"
        print_info "$(t "Erstelle QA-Home für Client:" "Creating QA home for client:") $project → $client_dir"
        run_install_one "$client_dir" "$(t "QA Agent Blueprint für" "QA Agent Blueprint for") $project"
        print_success "$(t "Client" "Client") $project $(t "fertig:" "done:") $client_dir"
      done
    fi
  fi

  print_success "$(t "Installation abgeschlossen!" "Installation complete!")"
  echo
}

post_install_hints() {
  if [ "$LANG_CODE" = "en" ]; then
    gum_style --border rounded --padding "1 2" --margin "1 0" --width 70 \
      "$(cat <<EOF
${C_BOLD}Next steps:${C_RESET}

1. ${C_CYAN}Restart Claude Code / opencode${C_RESET} (so plugins/hooks load)

2. ${C_CYAN}Authorize JIRA:${C_RESET}
   ${JIRA_KIND:-cloud} ${JIRA_URL:+@ $JIRA_URL}
   Cloud: /mcp → atlassian → OAuth
   Data Center: PAT in the keychain (security add-generic-password -s JIRA_PAT_<host> -a jira -w)

3. ${C_CYAN}Project onboarding:${C_RESET}
   /onboard-project
   JIRA project key: ${PROJECT_NAMES[0]:-SHOP}
   Deployment: ${JIRA_KIND:-cloud}
   Stage URL: (your stage URL)

4. ${C_CYAN}Test user credentials:${C_RESET}
   fill .env.playwright-secrets in the QA home (keys like SHOP_QA_STANDARD_PASSWORD)

5. ${C_CYAN}First ticket:${C_RESET}
   /test-ticket SHOP-123

${C_BOLD}Note:${C_RESET} Shadow mode is ON by default — JIRA reports are only
drafted until you write 'Shadow mode: off' in the project file.
EOF
)"
  else
    gum_style --border rounded --padding "1 2" --margin "1 0" --width 70 \
      "$(cat <<EOF
${C_BOLD}Nächste Schritte:${C_RESET}

1. ${C_CYAN}Claude Code / Opencode neu starten${C_RESET} (damit Plugin/Hooks laden)

2. ${C_CYAN}JIRA autorisieren:${C_RESET}
   ${JIRA_KIND:-cloud} ${JIRA_URL:+@ $JIRA_URL}
   Cloud: /mcp → atlassian → OAuth
   Data Center: PAT in Keychain (security add-generic-password -s JIRA_PAT_<host> -a jira -w)

3. ${C_CYAN}Projekt onboarding:${C_RESET}
   /onboard-project
   JIRA Project Key: ${PROJECT_NAMES[0]:-SHOP}
   Deployment: ${JIRA_KIND:-cloud}
   Stage URL: (deine Stage-URL)

4. ${C_CYAN}Test-User Credentials:${C_RESET}
   .env.playwright-secrets im QA-Home befüllen (Keys wie SHOP_QA_STANDARD_PASSWORD)

5. ${C_CYAN}Erstes Ticket testen:${C_RESET}
   /test-ticket SHOP-123

${C_BOLD}Hinweis:${C_RESET} Shadow Mode ist standardmäßig AN — JIRA-Kommentare
werden nur entworfen, bis du 'Shadow mode: off' im Projektfile setzt.
EOF
)"
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# ANSWER FILE (reproducible CI runs)
# ═══════════════════════════════════════════════════════════════════════

load_answer_file() {
  local f="$1"
  if [ ! -f "$f" ]; then
    print_error "$(t "Answer-File nicht gefunden:" "Answer file not found:") $f"
    exit 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    print_error "$(t "python3 wird für --answer-file benötigt." "python3 is required for --answer-file.")"
    exit 1
  fi
  local assignments
  assignments="$(python3 - "$f" <<'PY'
import json, shlex, sys

mapping = {
    "HARNESS_MODE": "HARNESS_MODE",
    "PROJECT_NAMES": "PROJECT_NAMES_ENV",
    "PROJECT_COUNT": "PROJECT_COUNT",
    "JIRA_KIND": "JIRA_KIND",
    "JIRA_URL": "JIRA_URL",
    "BROWSER_MODE": "BROWSER_MODE",
    "MODEL_SETUP": "MODEL_SETUP",
    "MODEL_CHEAP": "MODEL_CHEAP",
    "MODEL_STANDARD": "MODEL_STANDARD",
    "MODEL_DEEP": "MODEL_DEEP",
    "SKILL_PROFILE": "SKILL_PROFILE",
    "SKILLS_EXCLUDE": "CUSTOM_SKILLS_EXCLUDE",
    "QUICK": "QUICK",
}
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception as exc:  # noqa: BLE001 - report and abort
    sys.stderr.write(f"answer file is not valid JSON: {exc}\n")
    sys.exit(1)
if not isinstance(data, dict):
    sys.stderr.write("answer file must be a JSON object\n")
    sys.exit(1)
for key, val in data.items():
    var = mapping.get(key)
    if var is None:
        sys.stderr.write(f"ignoring unknown answer key: {key}\n")
        continue
    if isinstance(val, list):
        val = ",".join(str(v) for v in val)
    print(f"{var}={shlex.quote(str(val))}")
PY
)" || exit 1
  eval "$assignments"
  print_info "$(t "Answer-File geladen:" "Answer file loaded:") $f"
}

# ═══════════════════════════════════════════════════════════════════════
# MAIN
# ═══════════════════════════════════════════════════════════════════════

usage() {
  if [ "$LANG_CODE" = "en" ]; then
    cat <<EOF
Usage: ./install-wizard.sh [--target <path>] [--quick] [--project <key[,key]>]
                           [--answer-file <f>] [--json] [--lang de|en]
                           [--non-interactive]

Beautiful interactive installer for QA Agent Blueprint.

Options:
  --target <path>        Target directory (default: current directory)
  --quick                Preset run (plugin/cloud/headless, one project): only
                         the project key and the final confirmation are asked
  --project <key[,key]>  Project key(s); with --quick this skips the key question
  --answer-file <f>      JSON answers file; implies --non-interactive
  --json                 Print install-report.json to stdout (human output to stderr)
  --lang de|en           UI language (default: de)
  --non-interactive      Run without prompts (configure via environment variables)
  -h, --help             Show this help

The interactive flow preflights prerequisites, detects an existing install in
the target (update/uninstall/abort instead of a blind re-install), skips the
model-lane question outside opencode/shared, offers a dry-run preview before
writing, and ends with a post-install checklist. An install-report.json is
always written into the primary QA home.
EOF
  else
    cat <<EOF
Usage: ./install-wizard.sh [--target <path>] [--quick] [--project <key[,key]>]
                           [--answer-file <f>] [--json] [--lang de|en]
                           [--non-interactive]

Interaktiver Installer für das QA Agent Blueprint.

Optionen:
  --target <path>        Zielverzeichnis (Default: aktuelles Verzeichnis)
  --quick                Preset-Lauf (Plugin/Cloud/Headless, ein Projekt): nur
                         der Projekt-Key und die finale Bestätigung werden gefragt
  --project <key[,key]>  Projekt-Key(s); mit --quick entfällt auch die Key-Abfrage
  --answer-file <f>      JSON-Answer-File; impliziert --non-interactive
  --json                 install-report.json auf stdout (menschenlesbare Ausgabe nach stderr)
  --lang de|en           Sprache der Oberfläche (Default: de)
  --non-interactive      Ohne Abfragen laufen (Konfiguration per Env-Variablen)
  -h, --help             Diese Hilfe

Der interaktive Flow prüft Voraussetzungen, erkennt bestehende Installationen
im Ziel (Update/Deinstallieren/Abbrechen statt Blind-Neuinstall), fragt
Model-Lanes nur bei opencode/shared an, bietet eine Dry-Run-Vorschau vor dem
Schreiben und endet mit einer Nach-Install-Checkliste. Eine
install-report.json wird immer ins primäre QA-Home geschrieben.
EOF
  fi

  cat <<EOF

Environment variables for non-interactive mode:
  HARNESS_MODE=plugin|opencode|shared|integrate   (default: plugin)
  PROJECT_COUNT=1|2|3                             (derived from PROJECT_NAMES)
  PROJECT_NAMES="SHOP,ACME"                       (comma-separated; required when >1, default: SHOP)
  JIRA_KIND=cloud|datacenter                      (default: cloud)
  JIRA_URL=https://...                            (required for datacenter)
  BROWSER_MODE=headless|headful                   (default: headless)
  MODEL_SETUP=now|later|skip                      (default: skip)
  MODEL_CHEAP / MODEL_STANDARD / MODEL_DEEP=provider/model
                                                  (required for MODEL_SETUP=now with opencode/shared)
  SKILL_PROFILE=full|standard|minimal|custom      (default: full; integrate mode only)
  SKILLS_EXCLUDE="skill1,skill2"                  (required for SKILL_PROFILE=custom)
EOF
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --target) TARGET_DIR="${2:?--target needs a path}"; shift 2 ;;
      --target=*) TARGET_DIR="${1#*=}"; shift ;;
      --quick) QUICK=1; shift ;;
      --project) PROJECT_ARG="${2:?--project needs a key}"; shift 2 ;;
      --project=*) PROJECT_ARG="${1#*=}"; shift ;;
      --answer-file) ANSWER_FILE="${2:?--answer-file needs a path}"; NON_INTERACTIVE=1; shift 2 ;;
      --answer-file=*) ANSWER_FILE="${1#*=}"; NON_INTERACTIVE=1; shift ;;
      --json) JSON_MODE=1; shift ;;
      --lang) LANG_CODE="${2:?--lang needs de|en}"; shift 2 ;;
      --lang=*) LANG_CODE="${1#*=}"; shift ;;
      --non-interactive) NON_INTERACTIVE=1; shift ;;
      -h|--help)
        usage
        exit 0
        ;;
      *) print_error "$(t "Unbekannte Option:" "Unknown option:") $1"; exit 1 ;;
    esac
  done
  case "$LANG_CODE" in
    de|en) ;;
    *) print_error "--lang $(t "muss de|en sein" "must be de|en") ($(t "ist" "is"): '$LANG_CODE')"; exit 1 ;;
  esac
}

main() {
  parse_args "$@"

  if [ "$JSON_MODE" -eq 1 ]; then
    # Human output → stderr; the report JSON goes to the saved stdout.
    exec 3>&1
    exec 1>&2
  fi

  if [ -n "$ANSWER_FILE" ]; then
    load_answer_file "$ANSWER_FILE"
  fi
  if [ -n "$PROJECT_ARG" ]; then
    PROJECT_NAMES_ENV="$PROJECT_ARG"
  fi
  detect_target_state

  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    # Env values were preserved in the globals section; only fill gaps.
    HARNESS_MODE="${HARNESS_MODE:-plugin}"
    JIRA_KIND="${JIRA_KIND:-cloud}"
    BROWSER_MODE="${BROWSER_MODE:-headless}"
    MODEL_SETUP="${MODEL_SETUP:-skip}"
    SKILL_PROFILE="${SKILL_PROFILE:-full}"
    if [ -n "${SKILLS_EXCLUDE:-}" ]; then
      CUSTOM_SKILLS_EXCLUDE="$SKILLS_EXCLUDE"
    fi

    case "$PROJECT_COUNT" in
      ''|*[!0-9]*)
        print_error "PROJECT_COUNT $(t "muss eine Zahl sein" "must be a number") ($(t "ist" "is"): '$PROJECT_COUNT')."
        exit 1
        ;;
    esac

    if [ -n "$PROJECT_NAMES_ENV" ]; then
      IFS=',' read -ra PROJECT_NAMES <<< "$PROJECT_NAMES_ENV"
    elif [ "$PROJECT_COUNT" -gt 1 ]; then
      print_error "PROJECT_COUNT=$PROJECT_COUNT $(t "gesetzt, aber PROJECT_NAMES fehlt (z.B. PROJECT_NAMES=\"SHOP,ACME\")." "is set but PROJECT_NAMES is missing (e.g. PROJECT_NAMES=\"SHOP,ACME\").")"
      exit 1
    else
      PROJECT_NAMES=("SHOP")
    fi

    if [ "$PROJECT_COUNT" -ne "${#PROJECT_NAMES[@]}" ]; then
      print_warning "PROJECT_COUNT=$PROJECT_COUNT $(t "passt nicht zu" "does not match") ${#PROJECT_NAMES[@]} $(t "Namen in PROJECT_NAMES — es gelten die Namen." "names in PROJECT_NAMES — the names win.")"
    fi
    PROJECT_COUNT=${#PROJECT_NAMES[@]}

    if [ "$STATE_FOUND" -eq 1 ]; then
      print_warning "$(t "Bestehende Installation in" "Existing installation in") $TARGET_DIR ($STATE_LABELS) — $(t "Update/Reparatur-Modus (idempotent)." "update/repair mode (idempotent).")"
    fi
  else
    if [ ! -t 0 ] || [ ! -t 1 ]; then
      print_error "$(t "Kein interaktiver TTY. Für CI/CD: --non-interactive oder --answer-file nutzen (siehe --help)." "No interactive TTY. For CI/CD use --non-interactive or --answer-file (see --help).")"
      exit 1
    fi

    print_header
    preflight

    if [ "$STATE_FOUND" -eq 1 ]; then
      step_existing
    fi

    if [ "$QUICK" -eq 1 ]; then
      print_step "$(t "Schnell-Setup (Preset: Plugin + Cloud + Headless)" "Quick setup (preset: plugin + cloud + headless)")"
      HARNESS_MODE="${HARNESS_MODE:-plugin}"
      JIRA_KIND="${JIRA_KIND:-cloud}"
      BROWSER_MODE="${BROWSER_MODE:-headless}"
      MODEL_SETUP="skip"
      SKILL_PROFILE="full"
      if [ -n "$PROJECT_NAMES_ENV" ]; then
        IFS=',' read -ra PROJECT_NAMES <<< "$PROJECT_NAMES_ENV"
      else
        ask_project_name "$(t "Projekt-Key (JIRA Project Key, z.B. SHOP):" "Project key (JIRA project key, e.g. SHOP):")"
        PROJECT_NAMES=("$PROJECT_NAME_ANSWER")
      fi
      PROJECT_COUNT=${#PROJECT_NAMES[@]}
      print_success "$(t "Preset:" "Preset:") $HARNESS_MODE / $JIRA_KIND / $BROWSER_MODE — $(t "Projekte:" "Projects:") ${PROJECT_NAMES[*]}"
      echo
    else
      step_harness
      step_projects
      step_jira
      step_browser
      step_models
      step_skills
    fi
  fi

  context_warnings
  validate_answers

  if [ "$NON_INTERACTIVE" -eq 0 ]; then
    show_summary
    preview_changes

    if ! confirm_install; then
      print_warning "$(t "Abgebrochen." "Aborted.")"
      exit 0
    fi
  fi

  run_install
  post_install_doctor
  write_report
  post_install_hints

  if [ "$JSON_MODE" -eq 1 ]; then
    cat "$(primary_target)/install-report.json" >&3
  fi
}

main "$@"
