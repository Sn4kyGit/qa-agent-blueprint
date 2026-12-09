#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

#
# install-wizard.sh — Beautiful interactive installer for QA Agent Blueprint
#
# A Gum-powered TUI wizard that guides you through:
#   1. Harness selection (Claude Code Plugin / Opencode / Hybrid / Integrate)
#   2. Project/Client setup (single or multi-client with separate memory)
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
#
# Then executes the install with a clean summary.
#
# Usage: ./install-wizard.sh [--target <path>] [--quick] [--project <key[,key]>]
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
      print_error "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive nutzen (siehe --help)."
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
    print_error "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive nutzen (siehe --help)."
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
    print_error "Eingabe abgebrochen (EOF). Für CI/CD: --non-interactive nutzen (siehe --help)."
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
  print_error "$title fehlgeschlagen (exit $rc). Ausgabe:"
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
PROJECT_ARG=""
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
  gum_style --foreground 39 -- "Schritt $STEP_NO: $1"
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
      print_warning "Name darf nicht leer sein."
    elif ! valid_name "$PROJECT_NAME_ANSWER"; then
      print_warning "Ungültige Zeichen in '$PROJECT_NAME_ANSWER' (erlaubt: A-Z a-z 0-9 . _ -)."
    else
      return 0
    fi
  done
}

# ═══════════════════════════════════════════════════════════════════════
# PREFLIGHT & STATE DETECTION
# ═══════════════════════════════════════════════════════════════════════

check_cmd() {
  local cmd="$1" hint="$2"
  if command -v "$cmd" >/dev/null 2>&1; then
    print_success "$cmd verfügbar"
  else
    print_warning "$cmd fehlt — $hint"
  fi
}

# Advisory prerequisite report (install.sh enforces; this gives early feedback).
preflight() {
  print_section "Preflight"
  check_cmd node "Node.js ≥ 18 installieren (brew install node)"
  check_cmd git "wird für Plugin-Updates/Markets benötigt (brew install git)"
  check_cmd python3 "install.sh braucht python3 für Template-Merges"
  check_cmd jq "nur kosmetisch (Versionslabel im Wizard)"
  command -v gum >/dev/null 2>&1 || print_info "gum fehlt — schlichte Menüs statt TUI (voll funktionsfähig)"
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

  [ "$has_qa" -eq 1 ] && STATE_LABELS="$STATE_LABELS, QA-Home (.qa-home)"
  [ "$has_opencode" -eq 1 ] && STATE_LABELS="$STATE_LABELS, opencode-Surface (.opencode)"
  [ "$has_plugin" -eq 1 ] && STATE_LABELS="$STATE_LABELS, Plugin aktiv (settings.json)"
  [ "$has_integrate" -eq 1 ] && STATE_LABELS="$STATE_LABELS, integrierte Dateien (.claude/skills)"

  if [ -n "$STATE_LABELS" ]; then
    STATE_FOUND=1
    STATE_LABELS="${STATE_LABELS#, }"
  fi
}

# Interactive decision for an existing install: never reinstall blindly.
step_existing() {
  print_step "Bestehende Installation erkannt"
  print_warning "In $TARGET_DIR ist bereits installiert: $STATE_LABELS"
  [ -n "$STATE_MODE" ] && print_info "Erkannter Modus: $STATE_MODE"
  echo

  local choice
  choice=$(gum_choose "Was möchtest du tun?" \
    "🔄  Update / Reparieren — Wizard läuft weiter, die Installation wird aktualisiert (idempotent)" \
    "🗑  Deinstallieren      — bestehende Installation entfernen" \
    "✖  Abbrechen           — nichts ändern")

  case "$choice" in
    *Update*) print_info "Update-Modus — bestehende Dateien werden respektiert (SKIPPED/identisch)." ;;
    *Deinstallieren*)
      if [ "$STATE_MODE" = "plugin" ] || [ -z "$STATE_MODE" ]; then
        print_info "Plugin-Deinstallation:"
        print_info "  claude plugin uninstall qa-agent-blueprint"
        print_info "  claude plugin marketplace remove qa-agent-blueprint-marketplace"
        if gum_confirm "Jetzt ausführen?"; then
          command -v claude >/dev/null 2>&1 && {
            claude plugin uninstall qa-agent-blueprint || true
            claude plugin marketplace remove qa-agent-blueprint-marketplace || true
          }
        fi
      else
        gum_spin "Deinstalliere ($STATE_MODE)..." \
          bash "$BLUEPRINT_ROOT/install.sh" --uninstall --mode "$STATE_MODE" --target "$TARGET_DIR" --yes
      fi
      print_success "Deinstallation abgeschlossen."
      exit 0
      ;;
    *) print_warning "Abgebrochen."; exit 0 ;;
  esac
  echo
}

# Context-aware hints once the harness choice is known (advisory, not blocking).
context_warnings() {
  case "$HARNESS_MODE" in
    plugin|shared)
      command -v claude >/dev/null 2>&1 || \
        print_warning "claude CLI fehlt — für '$HARNESS_MODE' nötig: npm install -g @anthropic-ai/claude-code"
      ;;
  esac
  case "$HARNESS_MODE" in
    opencode|shared)
      command -v opencode >/dev/null 2>&1 || \
        print_warning "opencode CLI fehlt — für '$HARNESS_MODE' nötig: npm install -g opencode-ai"
      ;;
  esac
  if [ "$JIRA_KIND" = "datacenter" ] && ! command -v uv >/dev/null 2>&1; then
    print_warning "uv fehlt — der Data-Center-JIRA-Connector braucht uvx (brew install uv)"
  fi
  if [ "$STATE_FOUND" -eq 1 ] && { [ "$STATE_MODE" = "shared" ] || [ "$STATE_MODE" = "opencode" ]; } && \
     { [ "$HARNESS_MODE" = "plugin" ] || [ "$HARNESS_MODE" = "shared" ]; } && [ "$STATE_MODE" != "$HARNESS_MODE" ]; then
    print_warning "Moduswechsel erkannt ($STATE_MODE → $HARNESS_MODE): bestehende Symlinks können zu doppelter Skill-Registrierung führen. Vorher ggf. deinstallieren."
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# WIZARD STEPS
# ═══════════════════════════════════════════════════════════════════════

step_harness() {
  print_step "Harness auswählen"

  gum_style --foreground 39 -- "Wie möchtest du das Blueprint nutzen?"
  echo

  local choice
  choice=$(gum_choose "Harness wählen:" \
    "🔌  Claude Code Plugin   — Installation via 'claude plugin', alles im Plugin-Registry" \
    "🐚  Opencode (native)    — Modell-agnostisch, läuft mit deiner ~/.opencode Konfiguration" \
    "🔄  Hybrid / Shared      — Beide Harnesses parallel, ein QA-Home, geteilte Learnings" \
    "📎  Integrate (Expert)   — .claude/ wird ins Ziel-Repo kopiert; einziger Modus mit Skill-Profilen")

  case "$choice" in
    *Claude\ Code\ Plugin*) HARNESS_MODE="plugin" ;;
    *Opencode*) HARNESS_MODE="opencode" ;;
    *Hybrid*) HARNESS_MODE="shared" ;;
    *Integrate*) HARNESS_MODE="integrate" ;;
  esac

  print_success "Harness: $choice"
  echo
}

step_projects() {
  print_step "Projekt / Client Setup"

  if [ "$HARNESS_MODE" = "plugin" ]; then
    print_info "Im Plugin-Modus liegt das QA-Home im Target-Repo."
    print_info "Du kannst mehrere Projekte darin onboarden (jedes mit eigenem projects/<KEY>/)."
  fi

  local count
  count=$(gum_choose "Wie viele Projekte/Clients wirst du betreuen?" \
    "1  — Ein einzelnes Projekt (ein QA-Home, alles gemeinsam)" \
    "2  — Zwei Projekte/Clients (getrenntes Memory pro Client empfohlen)" \
    "3+ — Drei oder mehr (getrenntes Memory pro Client dringend empfohlen)")

  case "$count" in
    1\ *) PROJECT_COUNT=1 ;;
    2\ *) PROJECT_COUNT=2 ;;
    3+*) PROJECT_COUNT=3 ;;
  esac

  if [ "$PROJECT_COUNT" -gt 1 ]; then
    echo
    print_info "Für $PROJECT_COUNT Projekte legen wir getrennte QA-Homes an."
    print_info "Jedes bekommt eigenes projects/, memory/, evidence/ — kein Knowledge-Leak."
    echo

    local i
    for i in $(seq 1 "$PROJECT_COUNT"); do
      ask_project_name "Name/Key für Projekt $i (z.B. SHOP, ACME, CLIENT-X):"
      PROJECT_NAMES+=("$PROJECT_NAME_ANSWER")
    done

    print_success "Projekte: ${PROJECT_NAMES[*]}"
  else
    ask_project_name "Projekt-Key (JIRA Project Key, z.B. SHOP):"
    PROJECT_NAMES=("$PROJECT_NAME_ANSWER")
    print_success "Projekt: $PROJECT_NAME_ANSWER"
  fi
  echo
}

step_jira() {
  print_step "JIRA Konfiguration"

  local choice
  choice=$(gum_choose "Wo läuft euer JIRA?" \
    "☁️  Atlassian Cloud        — OAuth via /mcp, nichts weiter zu tun" \
    "🏢  Self-Hosted (Data Center) — PAT im macOS Keychain, URL erforderlich")

  case "$choice" in
    *Cloud*) JIRA_KIND="cloud" ;;
    *Data\ Center*) JIRA_KIND="datacenter" ;;
  esac

  if [ "$JIRA_KIND" = "datacenter" ]; then
    while :; do
      JIRA_URL="$(gum_input "JIRA Base URL (z.B. https://jira.firma.tld):" "https://jira.example.com")"
      case "$JIRA_URL" in
        http://*|https://*) break ;;
        *) print_warning "URL muss mit http:// oder https:// beginnen." ;;
      esac
    done
    print_success "JIRA: Data Center @ $JIRA_URL"
    echo
    print_info "PAT wird später im Keychain gespeichert: security add-generic-password -s JIRA_PAT_<host> -a jira -w"
  else
    JIRA_URL=""
    print_success "JIRA: Atlassian Cloud (OAuth)"
  fi
  echo
}

step_browser() {
  print_step "Browser Modus"

  local choice
  choice=$(gum_choose "Soll der Browser sichtbar sein?" \
    "👁️  Headful (sichtbar)   — Du siehst, was der Agent tut, gut für Debugging" \
    "🤖  Headless (unsichtbar) — Standard, Pflicht für CI/Unattended Runs")

  case "$choice" in
    *Headful*) BROWSER_MODE="headful" ;;
    *Headless*) BROWSER_MODE="headless" ;;
  esac

  print_success "Browser: $choice"
  echo
}

step_models() {
  # Only opencode/shared write model config — asking elsewhere is noise.
  if [ "$HARNESS_MODE" != "opencode" ] && [ "$HARNESS_MODE" != "shared" ]; then
    MODEL_SETUP="skip"
    print_info "Model-Lanes: bei Claude Code / Integrate wird nur das Haiku/Sonnet/Opus-Mapping erklärt, nichts geschrieben — Schritt übersprungen."
    echo
    return 0
  fi

  print_step "Model Lanes (optional)"
  print_info "Für Opencode werden die Modelle in opencode.json gespeichert (cheap/standard/deep)."

  if ! gum_confirm "Model-Lanes für cheap/standard/deep jetzt konfigurieren?"; then
    MODEL_SETUP="skip"
    print_info "Model-Setup übersprungen — kannst du später mit /model-setup nachholen"
    echo
    return 0
  fi

  local cheap="" standard="" deep=""
  cheap="$(gum_input "Cheap Lane (z.B. anthropic/claude-3-5-haiku):" "")"
  standard="$(gum_input "Standard Lane (z.B. anthropic/claude-3-5-sonnet):" "")"
  deep="$(gum_input "Deep Lane (z.B. anthropic/claude-3-5-opus):" "")"

  if [ -z "$cheap" ] || [ -z "$standard" ] || [ -z "$deep" ]; then
    MODEL_SETUP="skip"
    MODEL_CHEAP=""; MODEL_STANDARD=""; MODEL_DEEP=""
    print_warning "Nicht alle drei Lanes gesetzt — Model-Setup wird übersprungen (kein Override, deine ~/.opencode Wahl gilt)."
  else
    MODEL_SETUP="now"
    MODEL_CHEAP="$cheap"
    MODEL_STANDARD="$standard"
    MODEL_DEEP="$deep"
  fi

  print_success "Model-Setup: $MODEL_SETUP"
  echo
}

step_skills() {
  print_step "Skill Profil (optional)"

  # Skill profiles filter what gets COPIED — that is integrate mode only.
  # plugin/opencode/shared ship or link all skills (v1), so asking here would
  # promise something install.sh silently ignores.
  if [ "$HARNESS_MODE" != "integrate" ]; then
    SKILL_PROFILE="full"
    print_info "Skill-Profile greifen erst bei integrate-Installationen — hier werden alle 37 Skills installiert."
    print_info "Nach dem Setup kannst du mit /skill-review ein Profil prüfen lassen."
    echo
    return 0
  fi

  if ! gum_confirm "Skill-Profil auswählen? (Default: full = alle 37 Skills)"; then
    SKILL_PROFILE="full"
    print_info "Volles Profil (alle Skills) wird installiert"
    echo
    return 0
  fi

  local choice
  choice=$(gum_choose "Welches Profil?" \
    "📦  Full        — Alle 37 Skills (Default, maximum coverage)" \
    "📋  Standard    — Kern-Skills für Ticket-Testing + Reporting (~20 Skills)" \
    "🔧  Minimal     — Nur das Nötigste für test-ticket + report-to-jira (~10 Skills)" \
    "✂️  Custom      — Eigene Ausschluss-Liste definieren")

  case "$choice" in
    *Full*) SKILL_PROFILE="full" ;;
    *Standard*) SKILL_PROFILE="standard" ;;
    *Minimal*) SKILL_PROFILE="minimal" ;;
    *Custom*) SKILL_PROFILE="custom" ;;
  esac

  if [ "$SKILL_PROFILE" = "custom" ]; then
    CUSTOM_SKILLS_EXCLUDE=""
    while :; do
      CUSTOM_SKILLS_EXCLUDE="$(gum_input "Skills zum Ausschließen (kommagetrennt, z.B. visual-testing,security-testing):" "")"
      if [ -n "$CUSTOM_SKILLS_EXCLUDE" ]; then
        break
      fi
      print_warning "Mindestens einen Skill angeben."
    done
  fi

  print_success "Skill-Profil: $SKILL_PROFILE"
  echo
}

# ═══════════════════════════════════════════════════════════════════════
# VALIDATION (interactive answers AND non-interactive env contract)
# ═══════════════════════════════════════════════════════════════════════

validate_answers() {
  local ok=1 n

  case "$HARNESS_MODE" in
    plugin|opencode|shared|integrate) ;;
    *) print_error "HARNESS_MODE muss plugin|opencode|shared|integrate sein (ist: '${HARNESS_MODE:-leer}')."; ok=0 ;;
  esac
  case "$JIRA_KIND" in
    cloud|datacenter) ;;
    *) print_error "JIRA_KIND muss cloud|datacenter sein (ist: '${JIRA_KIND:-leer}')."; ok=0 ;;
  esac
  if [ "$JIRA_KIND" = "datacenter" ]; then
    case "$JIRA_URL" in
      http://*|https://*) ;;
      *) print_error "JIRA_URL muss mit http:// oder https:// beginnen (ist: '${JIRA_URL:-leer}')."; ok=0 ;;
    esac
  fi
  case "$BROWSER_MODE" in
    headless|headful) ;;
    *) print_error "BROWSER_MODE muss headless|headful sein (ist: '${BROWSER_MODE:-leer}')."; ok=0 ;;
  esac
  case "$MODEL_SETUP" in
    now|later|skip) ;;
    *) print_error "MODEL_SETUP muss now|later|skip sein (ist: '${MODEL_SETUP:-leer}')."; ok=0 ;;
  esac
  if [ "$MODEL_SETUP" = "now" ] && { [ "$HARNESS_MODE" = "opencode" ] || [ "$HARNESS_MODE" = "shared" ]; }; then
    if [ -z "$MODEL_CHEAP" ] || [ -z "$MODEL_STANDARD" ] || [ -z "$MODEL_DEEP" ]; then
      print_error "MODEL_SETUP=now braucht für opencode/shared MODEL_CHEAP, MODEL_STANDARD und MODEL_DEEP (provider/modell)."
      ok=0
    fi
  fi
  case "$SKILL_PROFILE" in
    full|standard|minimal|custom) ;;
    *) print_error "SKILL_PROFILE muss full|standard|minimal|custom sein (ist: '${SKILL_PROFILE:-leer}')."; ok=0 ;;
  esac
  if [ "$SKILL_PROFILE" = "custom" ] && [ -z "$CUSTOM_SKILLS_EXCLUDE" ]; then
    print_error "SKILL_PROFILE=custom braucht SKILLS_EXCLUDE (kommagetrennte Skill-Liste)."
    ok=0
  fi
  if [ "$HARNESS_MODE" != "integrate" ] && [ "$SKILL_PROFILE" != "full" ]; then
    print_warning "SKILL_PROFILE='$SKILL_PROFILE' greift nur bei --mode integrate und wird in '$HARNESS_MODE' ignoriert."
  fi

  if [ "${#PROJECT_NAMES[@]}" -eq 0 ]; then
    print_error "Keine Projektnamen vorhanden (PROJECT_NAMES=\"SHOP,ACME\" setzen)."
    ok=0
  else
    for n in "${PROJECT_NAMES[@]}"; do
      if [ -z "$n" ]; then
        print_error "Projektname darf nicht leer sein."
        ok=0
      elif ! valid_name "$n"; then
        print_error "Projektname '$n' enthält ungültige Zeichen (erlaubt: A-Z a-z 0-9 . _ -)."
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
  print_section "Zusammenfassung"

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
  gum_confirm "Installation so ausführen?"
}

# Optional dry-run preview: show what would be written before confirming.
preview_changes() {
  if [ "$NON_INTERACTIVE" -eq 1 ] || [ "$QUICK" -eq 1 ]; then
    return 0
  fi
  if ! gum_confirm "Vorschau der Änderungen ansehen (dry-run)?"; then
    return 0
  fi
  local preview_target
  if [ "$PROJECT_COUNT" -gt 1 ] && [ "$HARNESS_MODE" != "plugin" ]; then
    preview_target="$TARGET_DIR/qa-home-${PROJECT_NAMES[0]}"
    mkdir -p "$preview_target"
    print_info "Vorschau für den ersten Client: $preview_target"
  else
    preview_target="$TARGET_DIR"
    print_info "Vorschau für: $preview_target"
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
  print_section "Nach-Install-Check"
  local check_dir="$TARGET_DIR"
  if [ "$PROJECT_COUNT" -gt 1 ] && [ "$HARNESS_MODE" != "plugin" ]; then
    check_dir="$TARGET_DIR/qa-home-${PROJECT_NAMES[0]}"
  fi
  if [ -f "$check_dir/.qa-home" ]; then
    print_success ".qa-home Marker gesetzt ($check_dir)"
  else
    print_warning ".qa-home Marker fehlt in $check_dir"
  fi
  if [ -d "$check_dir/.opencode" ] || [ -d "$check_dir/.claude" ]; then
    print_success "Surface vorhanden (.opencode/.claude)"
  else
    print_warning "Keine Surface (.opencode/.claude) gefunden"
  fi
  case "$HARNESS_MODE" in
    plugin|shared)
      if [ -f "$check_dir/.claude/settings.json" ] && \
         grep -q '"qa-agent-blueprint@qa-agent-blueprint-marketplace"[[:space:]]*:[[:space:]]*true' "$check_dir/.claude/settings.json" 2>/dev/null; then
        print_success "Plugin in settings.json aktiv"
      else
        print_warning "Plugin-Key nicht in settings.json gefunden"
      fi
      ;;
  esac
  print_info "Voll-Check jederzeit: npx qa-agent-blueprint doctor --target $check_dir"
  echo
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

  gum_spin "Installiere $label..." \
    bash "$BLUEPRINT_ROOT/install.sh" "${install_args[@]}"
}

run_install() {
  print_section "Installation"

  if [ "$PROJECT_COUNT" -eq 1 ]; then
    run_install_one "$TARGET_DIR" "QA Agent Blueprint"
  else
    # Multi-client: explain the proper workflow
    print_warning "Multi-Client Setup: Jeder Client braucht sein eigenes QA-Home (getrenntes projects/, memory/, evidence/)."
    print_info "Der Blueprint trennt Knowledge strikt nach Client-Grenzen — kein Leak möglich."
    echo

    if [ "$HARNESS_MODE" = "plugin" ]; then
      print_info "Plugin-Modus: Führe den Wizard in JEDEM Client-Projekt-Repo separat aus."
      echo
      local project
      for project in "${PROJECT_NAMES[@]}"; do
        print_info "  Client $project:"
        print_info "    cd /path/to/$project-repo && $0 --target ."
      done
      echo

      # Run once for the current target (user is likely in one of the client repos)
      run_install_one "$TARGET_DIR" "QA Agent Blueprint (aktuelles Verzeichnis)"
    else
      # Opencode/Shared: separate QA homes in subdirectories
      local project client_dir
      for project in "${PROJECT_NAMES[@]}"; do
        client_dir="$TARGET_DIR/qa-home-$project"
        print_info "Erstelle QA-Home für Client: $project → $client_dir"
        run_install_one "$client_dir" "QA Agent Blueprint für $project"
        print_success "Client $project fertig: $client_dir"
      done
    fi
  fi

  print_success "Installation abgeschlossen!"
  echo
}

post_install_hints() {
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
}

# ═══════════════════════════════════════════════════════════════════════
# MAIN
# ═══════════════════════════════════════════════════════════════════════

usage() {
  cat <<EOF
Usage: ./install-wizard.sh [--target <path>] [--quick] [--project <key[,key]>]
                           [--non-interactive]

Beautiful interactive installer for QA Agent Blueprint.

Options:
  --target <path>        Target directory (default: current directory)
  --quick                Preset run (plugin/cloud/headless, one project): only
                         the project key and the final confirmation are asked
  --project <key[,key]>  Project key(s); with --quick this skips the key question
  --non-interactive      Run without prompts (configure via environment variables)
  -h, --help             Show this help

The interactive flow preflights prerequisites, detects an existing install in
the target (update/uninstall/abort instead of a blind re-install), skips the
model-lane question outside opencode/shared, offers a dry-run preview before
writing, and ends with a post-install checklist.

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
      --non-interactive) NON_INTERACTIVE=1; shift ;;
      -h|--help)
        usage
        exit 0
        ;;
      *) print_error "Unknown option: $1"; exit 1 ;;
    esac
  done
}

main() {
  parse_args "$@"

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
        print_error "PROJECT_COUNT muss eine Zahl sein (ist: '$PROJECT_COUNT')."
        exit 1
        ;;
    esac

    if [ -n "$PROJECT_NAMES_ENV" ]; then
      IFS=',' read -ra PROJECT_NAMES <<< "$PROJECT_NAMES_ENV"
    elif [ "$PROJECT_COUNT" -gt 1 ]; then
      print_error "PROJECT_COUNT=$PROJECT_COUNT gesetzt, aber PROJECT_NAMES fehlt (z.B. PROJECT_NAMES=\"SHOP,ACME\")."
      exit 1
    else
      PROJECT_NAMES=("SHOP")
    fi

    if [ "$PROJECT_COUNT" -ne "${#PROJECT_NAMES[@]}" ]; then
      print_warning "PROJECT_COUNT=$PROJECT_COUNT passt nicht zu ${#PROJECT_NAMES[@]} Namen in PROJECT_NAMES — es gelten die Namen."
    fi
    PROJECT_COUNT=${#PROJECT_NAMES[@]}

    if [ "$STATE_FOUND" -eq 1 ]; then
      print_warning "Bestehende Installation in $TARGET_DIR ($STATE_LABELS) — Update/Reparatur-Modus (idempotent)."
    fi
  else
    if [ ! -t 0 ] || [ ! -t 1 ]; then
      print_error "Kein interaktiver TTY. Für CI/CD: --non-interactive nutzen (siehe --help)."
      exit 1
    fi

    print_header
    preflight

    if [ "$STATE_FOUND" -eq 1 ]; then
      step_existing
    fi

    if [ "$QUICK" -eq 1 ]; then
      print_step "Schnell-Setup (Preset: Plugin + Cloud + Headless)"
      HARNESS_MODE="${HARNESS_MODE:-plugin}"
      JIRA_KIND="${JIRA_KIND:-cloud}"
      BROWSER_MODE="${BROWSER_MODE:-headless}"
      MODEL_SETUP="skip"
      SKILL_PROFILE="full"
      if [ -n "$PROJECT_NAMES_ENV" ]; then
        IFS=',' read -ra PROJECT_NAMES <<< "$PROJECT_NAMES_ENV"
      else
        ask_project_name "Projekt-Key (JIRA Project Key, z.B. SHOP):"
        PROJECT_NAMES=("$PROJECT_NAME_ANSWER")
      fi
      PROJECT_COUNT=${#PROJECT_NAMES[@]}
      print_success "Preset: $HARNESS_MODE / $JIRA_KIND / $BROWSER_MODE — Projekte: ${PROJECT_NAMES[*]}"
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
      print_warning "Abgebrochen."
      exit 0
    fi
  fi

  run_install
  post_install_doctor
  post_install_hints
}

main "$@"
