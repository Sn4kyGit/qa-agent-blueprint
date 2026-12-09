#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

#
# install-wizard.sh — Beautiful interactive installer for QA Agent Blueprint
#
# A Gum-powered TUI wizard that guides you through:
#   1. Harness selection (Claude Code Plugin / Opencode / Hybrid)
#   2. Project/Client setup (single or multi-client with separate memory)
#   3. JIRA configuration (Cloud / Data Center)
#   4. Browser mode (headless / headful)
#   5. Model lanes (optional)
#   6. Skill profile (optional)
#
# Then executes the install with a clean summary.
#
# Usage: ./install-wizard.sh [--target <path>] [--non-interactive]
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

gum_style() {
  if [ $HAS_GUM -eq 1 ]; then
    gum style "$@"
  else
    printf "%s\n" "$2"
  fi
}

gum_choose() {
  local header="$1"; shift
  if [ $HAS_GUM -eq 1 ]; then
    gum choose --header "$header" "$@"
  else
    printf "%s\n" "$header"
    select opt in "$@"; do
      printf "%s\n" "$opt"
      break
    done
  fi
}

gum_input() {
  local prompt="$1"; shift
  local placeholder="${1:-}"
  if [ $HAS_GUM -eq 1 ]; then
    if [ -n "$placeholder" ]; then
      gum input --prompt "$prompt" --placeholder "$placeholder"
    else
      gum input --prompt "$prompt"
    fi
  else
    if [ -n "$placeholder" ]; then
      read -rp "$prompt [$placeholder]: " val
      printf "%s\n" "${val:-$placeholder}"
    else
      read -rp "$prompt: " val
      printf "%s\n" "$val"
    fi
  fi
}

gum_confirm() {
  local prompt="$1"
  if [ $HAS_GUM -eq 1 ]; then
    gum confirm "$prompt"
  else
    read -rp "$prompt [y/N]: " yn
    case "$yn" in [Yy]*) return 0;; *) return 1;; esac
  fi
}

gum_spin() {
  local title="$1"; shift
  if [ $HAS_GUM -eq 1 ]; then
    gum spin --title "$title" -- "$@"
  else
    printf "%s... " "$title"
    "$@"
    printf "done\n"
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# GLOBALS
# ══════════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BLUEPRINT_ROOT="$SCRIPT_DIR"
TARGET_DIR="$PWD"
NON_INTERACTIVE=0

# Wizard answers
HARNESS_MODE=""           # plugin | opencode | shared
PROJECT_COUNT=1           # 1 = single, >1 = multi-client
PROJECT_NAMES=()          # array of project keys
JIRA_KIND=""              # cloud | datacenter
JIRA_URL=""               # for datacenter
BROWSER_MODE=""           # headless | headful
MODEL_SETUP=""            # now | later | skip
SKILL_PROFILE=""          # full | standard | minimal | custom
CUSTOM_SKILLS_EXCLUDE=""  # comma-separated

# ═══════════════════════════════════════════════════════════════════════
# HELPERS
# ═══════════════════════════════════════════════════════════════════════

print_header() {
  clear
  gum_style --foreground 212 --border double --align center --width 70 --margin "1 0" \
    "QA Agent Blueprint Installer" \
    "v$(jq -r .version "$BLUEPRINT_ROOT/.claude-plugin/plugin.json" 2>/dev/null || echo "dev")"
  echo
}

print_step() {
  local step="$1"
  local total="$2"
  local title="$3"
  gum_style --foreground 240 -- "────────────────────────────────────────"
  gum_style --foreground 39 -- "Step $step/$total: $title"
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

# ═══════════════════════════════════════════════════════════════════════
# WIZARD STEPS
# ═══════════════════════════════════════════════════════════════════════

step_harness() {
  print_step 1 6 "Harness auswählen"

  gum_style --foreground 39 -- "Wie möchtest du das Blueprint nutzen?"
  echo

  local choice
  choice=$(gum_choose "Harness wählen:" \
    "🔌  Claude Code Plugin   — Installation via 'claude plugin', alles im Plugin-Registry" \
    "🐚  Opencode (native)    — Modell-agnostisch, läuft mit deiner ~/.opencode Konfiguration" \
    "🔄  Hybrid / Shared      — Beide Harnesses parallel, ein QA-Home, geteilte Learnings")

  case "$choice" in
    *Claude\ Code\ Plugin*) HARNESS_MODE="plugin" ;;
    *Opencode*) HARNESS_MODE="opencode" ;;
    *Hybrid*) HARNESS_MODE="shared" ;;
  esac

  print_success "Harness: $choice"
  echo
}

step_projects() {
  print_step 2 6 "Projekt / Client Setup"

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

    for i in $(seq 1 "$PROJECT_COUNT"); do
      local name
      name=$(gum_input "Name/Key für Projekt $i (z.B. SHOP, ACME, CLIENT-X):" "SHOP")
      PROJECT_NAMES+=("$name")
    done

    print_success "Projekte: ${PROJECT_NAMES[*]}"
  else
    local name
    name=$(gum_input "Projekt-Key (JIRA Project Key, z.B. SHOP):" "SHOP")
    PROJECT_NAMES=("$name")
    print_success "Projekt: $name"
  fi
  echo
}

step_jira() {
  print_step 3 6 "JIRA Konfiguration"

  local choice
  choice=$(gum_choose "Wo läuft euer JIRA?" \
    "☁️  Atlassian Cloud        — OAuth via /mcp, nichts weiter zu tun" \
    "🏢  Self-Hosted (Data Center) — PAT im macOS Keychain, URL erforderlich")

  case "$choice" in
    *Cloud*) JIRA_KIND="cloud" ;;
    *Data\ Center*) JIRA_KIND="datacenter" ;;
  esac

  if [ "$JIRA_KIND" = "datacenter" ]; then
    JIRA_URL=$(gum_input "JIRA Base URL (z.B. https://jira.firma.tld):" "https://jira.example.com")
    print_success "JIRA: Data Center @ $JIRA_URL"
    echo
    print_info "PAT wird später im Keychain gespeichert: security add-generic-password -s JIRA_PAT_<host> -a jira -w"
  else
    print_success "JIRA: Atlassian Cloud (OAuth)"
  fi
  echo
}

step_browser() {
  print_step 4 6 "Browser Modus"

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
  print_step 5 6 "Model Lanes (optional)"

  if ! gum_confirm "Model-Lanes für cheap/standard/deep jetzt konfigurieren?"; then
    MODEL_SETUP="skip"
    print_info "Model-Setup übersprungen — kannst du später mit /model-setup nachholen"
    echo
    return
  fi

  MODEL_SETUP="now"

  # For opencode, we need to know the models
  if [ "$HARNESS_MODE" = "opencode" ] || [ "$HARNESS_MODE" = "shared" ]; then
    print_info "Für Opencode werden die Modelle in opencode.json gespeichert."
    print_info "Drücke Enter für Default (deine ~/.opencode Wahl) oder gib Provider/Modell an."
    echo

    local cheap standard deep
    cheap=$(gum_input "Cheap Lane (z.B. anthropic/claude-3-5-haiku):" "")
    standard=$(gum_input "Standard Lane (z.B. anthropic/claude-3-5-sonnet):" "")
    deep=$(gum_input "Deep Lane (z.B. anthropic/claude-3-5-opus):" "")

    MODEL_CHEAP="$cheap"
    MODEL_STANDARD="$standard"
    MODEL_DEEP="$deep"
  else
    print_info "Unter Claude Code: Haiku/Sonnet/Opus Mapping wird erklärt, keine Datei geschrieben."
  fi

  print_success "Model-Setup: $MODEL_SETUP"
  echo
}

step_skills() {
  print_step 6 6 "Skill Profil (optional)"

  if ! gum_confirm "Skill-Profil auswählen? (Default: full = alle 37 Skills)"; then
    SKILL_PROFILE="full"
    print_info "Volles Profil (alle Skills) wird installiert"
    echo
    return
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
    CUSTOM_SKILLS_EXCLUDE=$(gum_input "Skills zum Ausschließen (kommagetrennt, z.B. visual-testing,security-testing):" "")
  fi

  print_success "Skill-Profil: $SKILL_PROFILE"
  echo
}

# ═══════════════════════════════════════════════════════════════════════
# SUMMARY & CONFIRMATION
# ═══════════════════════════════════════════════════════════════════════

show_summary() {
  print_step "📋" 6 "Zusammenfassung"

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

# ═══════════════════════════════════════════════════════════════════════
# EXECUTION
# ═══════════════════════════════════════════════════════════════════════

build_install_args() {
  local args=("--target" "$TARGET_DIR")

  case "$HARNESS_MODE" in
    plugin) args+=("--mode" "plugin") ;;
    opencode) args+=("--mode" "opencode") ;;
    shared) args+=("--mode" "shared") ;;
  esac

  if [ "$JIRA_KIND" = "datacenter" ]; then
    args+=("--jira" "datacenter" "--jira-url" "$JIRA_URL")
  else
    args+=("--jira" "cloud")
  fi

  args+=("--browser" "$BROWSER_MODE")
  args+=("--model-setup" "$MODEL_SETUP")

  if [ -n "${MODEL_CHEAP:-}" ]; then args+=("--cheap" "$MODEL_CHEAP"); fi
  if [ -n "${MODEL_STANDARD:-}" ]; then args+=("--standard" "$MODEL_STANDARD"); fi
  if [ -n "${MODEL_DEEP:-}" ]; then args+=("--deep" "$MODEL_DEEP"); fi

  args+=("--skill-profile" "$SKILL_PROFILE")
  if [ -n "${CUSTOM_SKILLS_EXCLUDE:-}" ]; then
    args+=("--skills-exclude" "$CUSTOM_SKILLS_EXCLUDE")
  fi

  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    args+=("--yes")
  fi

  printf '%s\n' "${args[@]}"
}

run_install() {
  print_step "⚙️" 6 "Installation läuft..."

  if [ "$PROJECT_COUNT" -eq 1 ]; then
    # Single project - one install
    local install_args=()
    while IFS= read -r line; do
      install_args+=("$line")
    done < <(build_install_args)

    gum_spin "Installiere QA Agent Blueprint..." \
      bash "$BLUEPRINT_ROOT/install.sh" "${install_args[@]}"
  else
    # Multi-client: explain the proper workflow
    print_warning "Multi-Client Setup: Jeder Client braucht sein eigenes QA-Home (getrenntes projects/, memory/, evidence/)."
    print_info "Der Blueprint trennt Knowledge strikt nach Client-Grenzen — kein Leak möglich."
    echo

    if [ "$HARNESS_MODE" = "plugin" ]; then
      print_info "Plugin-Modus: Führe den Wizard in JEDEM Client-Projekt-Repo separat aus."
      echo
      for project in "${PROJECT_NAMES[@]}"; do
        print_info "  Client $project:"
        print_info "    cd /path/to/$project-repo && $0 --target ."
      done
      echo

      # Run once for current directory (user is likely in one of the client repos)
      local install_args=()
      while IFS= read -r line; do
        install_args+=("$line")
      done < <(build_install_args)

      gum_spin "Installiere QA Agent Blueprint (aktuelles Verzeichnis)..." \
        bash "$BLUEPRINT_ROOT/install.sh" "${install_args[@]}"
    else
      # Opencode/Shared: separate QA homes in subdirectories
      local base_dir="$TARGET_DIR"
      for project in "${PROJECT_NAMES[@]}"; do
        local client_dir="$base_dir/qa-home-$project"
        print_info "Erstelle QA-Home für Client: $project → $client_dir"

        local install_args=("--target" "$client_dir")
        case "$HARNESS_MODE" in
          plugin) install_args+=("--mode" "plugin") ;;
          opencode) install_args+=("--mode" "opencode") ;;
          shared) install_args+=("--mode" "shared") ;;
        esac

        if [ "$JIRA_KIND" = "datacenter" ]; then
          install_args+=("--jira" "datacenter" "--jira-url" "$JIRA_URL")
        else
          install_args+=("--jira" "cloud")
        fi

        install_args+=("--browser" "$BROWSER_MODE")
        install_args+=("--model-setup" "$MODEL_SETUP")
        if [ -n "${MODEL_CHEAP:-}" ]; then install_args+=("--cheap" "$MODEL_CHEAP"); fi
        if [ -n "${MODEL_STANDARD:-}" ]; then install_args+=("--standard" "$MODEL_STANDARD"); fi
        if [ -n "${MODEL_DEEP:-}" ]; then install_args+=("--deep" "$MODEL_DEEP"); fi

        install_args+=("--skill-profile" "$SKILL_PROFILE")
        if [ -n "${CUSTOM_SKILLS_EXCLUDE:-}" ]; then
          install_args+=("--skills-exclude" "$CUSTOM_SKILLS_EXCLUDE")
        fi
        if [ "$NON_INTERACTIVE" -eq 1 ]; then
          install_args+=("--yes")
        fi

        gum_spin "Installiere QA Agent Blueprint für $project..." \
          bash "$BLUEPRINT_ROOT/install.sh" "${install_args[@]}"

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
   ~/.env.playwright-secrets befüllen (Keys wie SHOP_QA_STANDARD_PASSWORD)

5. ${C_CYAN}Erstes Ticket testen:${C_RESET}
   /test-ticket SHOP-123
EOF
)"
}

# ═══════════════════════════════════════════════════════════════════════
# MAIN
# ═══════════════════════════════════════════════════════════════════════

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --target) TARGET_DIR="$2"; shift 2 ;;
      --non-interactive) NON_INTERACTIVE=1; shift ;;
      -h|--help)
        cat <<EOF
Usage: ./install-wizard.sh [--target <path>] [--non-interactive]

Beautiful interactive installer for QA Agent Blueprint.

Options:
  --target <path>        Target directory (default: current directory)
  --non-interactive      Run without prompts (requires all env vars set)
  -h, --help             Show this help

Environment variables for non-interactive mode:
  HARNESS_MODE=plugin|opencode|shared
  PROJECT_COUNT=1|2|3
  PROJECT_NAMES="SHOP,ACME"  (comma-separated)
  JIRA_KIND=cloud|datacenter
  JIRA_URL=https://...
  BROWSER_MODE=headless|headful
  MODEL_SETUP=now|later|skip
  SKILL_PROFILE=full|standard|minimal|custom
  SKILLS_EXCLUDE="skill1,skill2"
EOF
        exit 0
        ;;
      *) print_error "Unknown option: $1"; exit 1 ;;
    esac
  done
}

main() {
  parse_args "$@"

  # Non-interactive mode: read from env
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    HARNESS_MODE="${HARNESS_MODE:-plugin}"
    PROJECT_COUNT="${PROJECT_COUNT:-1}"
    IFS=',' read -ra PROJECT_NAMES <<< "${PROJECT_NAMES:-SHOP}"
    PROJECT_COUNT=${#PROJECT_NAMES[@]}
    JIRA_KIND="${JIRA_KIND:-cloud}"
    JIRA_URL="${JIRA_URL:-}"
    BROWSER_MODE="${BROWSER_MODE:-headless}"
    MODEL_SETUP="${MODEL_SETUP:-skip}"
    SKILL_PROFILE="${SKILL_PROFILE:-full}"
    CUSTOM_SKILLS_EXCLUDE="${SKILLS_EXCLUDE:-}"
  else
    print_header

    step_harness
    step_projects
    step_jira
    step_browser
    step_models
    step_skills

    show_summary

    if ! confirm_install; then
      print_warning "Abgebrochen."
      exit 0
    fi
  fi

  run_install
  post_install_hints
}

main "$@"