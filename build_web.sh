#!/usr/bin/env bash
# ==============================================================================
# Flutter Web Release Build Automation Script
# Supports macOS (Bash 3.2+) and Linux (Bash 4+).
# Dynamically detects flavors from lib/main_*.dart, version from pubspec.yaml,
# web metadata from web/index.html, and source-map flags from Flutter CLI.
# ==============================================================================

set -u
set -o pipefail

# ------------------------------------------------------------------------------
# Colors & Formatting
# ------------------------------------------------------------------------------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[31m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'
  C_CYAN=$'\033[36m'
else
  C_RESET=""
  C_BOLD=""
  C_DIM=""
  C_RED=""
  C_GREEN=""
  C_YELLOW=""
  C_BLUE=""
  C_CYAN=""
fi

print_header() {
  local title="$1"
  echo ""
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
  printf "${C_CYAN}${C_BOLD}  %s${C_RESET}\n" "$title"
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
  echo ""
}

step_msg() {
  echo "${C_BLUE}${C_BOLD}$1${C_RESET} $2"
}

success() {
  echo "${C_GREEN}[OK]${C_RESET} $1"
}

warn() {
  echo "${C_YELLOW}[WARN]${C_RESET} $1"
}

error_exit() {
  echo "" >&2
  echo "${C_RED}${C_BOLD}[ERROR]${C_RESET} $1" >&2
  echo "" >&2
  exit 1
}

# ------------------------------------------------------------------------------
# Project Root & Prerequisites Check
# ------------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || error_exit "Failed to change directory to $SCRIPT_DIR."

[ -f "pubspec.yaml" ] || error_exit "pubspec.yaml not found. Run this script from the Flutter project root."
[ -d "web" ] || error_exit "web/ directory not found in project root."
[ -f "web/index.html" ] || error_exit "web/index.html not found."

command -v flutter >/dev/null 2>&1 || error_exit "Flutter CLI is not installed or not in PATH."

# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------
to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

flavor_display_name() {
  local f
  f="$(to_lower "$1")"
  case "$f" in
    dev|development) echo "Development" ;;
    staging|stg)     echo "Staging" ;;
    uat)             echo "UAT" ;;
    prod|production) echo "Production" ;;
    default)         echo "Default" ;;
    *)
      awk -v s="$1" 'BEGIN { print toupper(substr(s, 1, 1)) substr(s, 2) }'
      ;;
  esac
}

human_bytes() {
  local bytes="$1"
  awk -v b="$bytes" 'BEGIN {
    if (b >= 1048576) {
      printf "%.2f MB (%d bytes)", b / 1048576, b
    } else if (b >= 1024) {
      printf "%.2f KB (%d bytes)", b / 1024, b
    } else {
      printf "%d bytes", b
    }
  }'
}

human_dir_size() {
  local dir="$1"
  if [ ! -d "$dir" ]; then
    echo "N/A"
    return
  fi
  local kb
  kb="$(du -sk "$dir" 2>/dev/null | awk '{print $1}')"
  if [ -n "$kb" ]; then
    human_bytes $((kb * 1024))
  else
    echo "N/A"
  fi
}

format_duration() {
  local total="$1"
  local mins=$((total / 60))
  local secs=$((total % 60))
  if [ "$mins" -gt 0 ]; then
    printf "%dm %ds" "$mins" "$secs"
  else
    printf "%ds" "$secs"
  fi
}

# Resolve a non-overwriting destination directory path.
resolve_unique_dir() {
  local parent_dir="$1"
  local folder_name="$2"
  local target="${parent_dir}/${folder_name}"

  if [ -e "$target" ]; then
    local counter=1
    while [ -e "${parent_dir}/${folder_name}_${counter}" ]; do
      counter=$((counter + 1))
    done
    target="${parent_dir}/${folder_name}_${counter}"
  fi
  printf '%s' "$target"
}

copy_web_dir_no_overwrite() {
  local src_dir="$1"
  local parent_dir="$2"
  local folder_name="$3"

  mkdir -p "$parent_dir" || error_exit "Failed to create directory: $parent_dir"
  local target
  target="$(resolve_unique_dir "$parent_dir" "$folder_name")"
  mkdir -p "$target" || error_exit "Failed to create directory: $target"

  cp -R "${src_dir}/." "$target/" || error_exit "Failed to copy web build output to $target."
  printf '%s' "$target"
}

run_checked() {
  local cmd_label="$1"
  shift
  if ! "$@"; then
    error_exit "Command failed: ${cmd_label}"
  fi
}

# ------------------------------------------------------------------------------
# Tooling & Project Inspection
# ------------------------------------------------------------------------------
check_tools_and_flags() {
  local version_out help_out
  version_out="$(flutter --version 2>/dev/null || true)"
  FLUTTER_VERSION="$(printf '%s\n' "$version_out" | awk '/^Flutter / { print $2; exit }')"
  DART_VERSION="$(printf '%s\n' "$version_out" | awk '/Dart / { for (i=1; i<=NF; i++) if ($i=="Dart") { print $(i+1); exit } }')"
  FLUTTER_VERSION="${FLUTTER_VERSION:-Unknown}"
  DART_VERSION="${DART_VERSION:-Unknown}"

  help_out="$(flutter build web --help 2>/dev/null || true)"
  SUPPORTS_SOURCE_MAPS="false"
  SUPPORTS_NO_SOURCE_MAPS="false"
  if printf '%s\n' "$help_out" | grep -q -- '--\[no-\]source-maps\|--source-maps'; then
    SUPPORTS_SOURCE_MAPS="true"
  fi
  if printf '%s\n' "$help_out" | grep -q -- '--\[no-\]source-maps\|--no-source-maps'; then
    SUPPORTS_NO_SOURCE_MAPS="true"
  fi
}

read_pubspec_and_web_metadata() {
  PUBSPEC_NAME="$(awk -F: '/^name:[[:space:]]*/ { gsub(/["'\''[:space:]]/, "", $2); print $2; exit }' pubspec.yaml)"
  PUBSPEC_VERSION="$(awk -F: '/^version:[[:space:]]*/ { gsub(/["'\''[:space:]]/, "", $2); print $2; exit }' pubspec.yaml)"

  [ -n "$PUBSPEC_VERSION" ] || error_exit "Could not read 'version:' from pubspec.yaml."

  APP_VERSION_NAME="${PUBSPEC_VERSION%%+*}"
  if [[ "$PUBSPEC_VERSION" == *"+"* ]]; then
    APP_VERSION_CODE="${PUBSPEC_VERSION#*+}"
  else
    APP_VERSION_CODE="1"
  fi
  APP_VERSION_FULL="${APP_VERSION_NAME}+${APP_VERSION_CODE}"

  WEB_TITLE="$(awk -F'[<>]' '/<title>/ { print $3; exit }' web/index.html | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  WEB_TITLE="${WEB_TITLE:-$PUBSPEC_NAME}"
  APP_DISPLAY_NAME="$WEB_TITLE"
}

discover_web_flavors() {
  FLAVOR_IDS=()
  FLAVOR_ENTRYPOINTS=()
  FLAVOR_ENV_FILES=()

  local entry_file fid env_file
  for entry_file in lib/main_*.dart; do
    [ -f "$entry_file" ] || continue
    fid="${entry_file#lib/main_}"
    fid="${fid%.dart}"
    [ -n "$fid" ] || continue

    env_file=""
    for candidate in ".env.${fid}" ".env.${fid}.json" "env/${fid}.env" "env/${fid}.json"; do
      if [ -f "$candidate" ]; then
        env_file="$candidate"
        break
      fi
    done

    FLAVOR_IDS+=("$fid")
    FLAVOR_ENTRYPOINTS+=("$entry_file")
    FLAVOR_ENV_FILES+=("$env_file")
  done

  if [ "${#FLAVOR_IDS[@]}" -eq 0 ] && [ -f "lib/main.dart" ]; then
    FLAVOR_IDS+=("default")
    FLAVOR_ENTRYPOINTS+=("lib/main.dart")
    FLAVOR_ENV_FILES+=("")
  fi

  [ "${#FLAVOR_IDS[@]}" -gt 0 ] || error_exit "No Dart entry points found (expected lib/main_<flavor>.dart or lib/main.dart)."
}

# ------------------------------------------------------------------------------
# Interactive Selection
# ------------------------------------------------------------------------------
select_flavor() {
  print_header "Flutter Web Build Tool"
  echo "${C_BOLD}Select Build Flavor:${C_RESET}"
  echo ""

  local count="${#FLAVOR_IDS[@]}"
  local i
  for ((i = 0; i < count; i++)); do
    local fid="${FLAVOR_IDS[$i]}"
    local label
    label="$(flavor_display_name "$fid")"
    printf "  %d. %-14s ${C_DIM}(flavor: %s, target: %s)${C_RESET}\n" \
      $((i + 1)) "$label" "$fid" "${FLAVOR_ENTRYPOINTS[$i]}"
  done
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-${count}): " choice
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$count" ]; then
      local idx=$((choice - 1))
      SELECTED_FLAVOR="${FLAVOR_IDS[$idx]}"
      SELECTED_FLAVOR_LABEL="$(flavor_display_name "$SELECTED_FLAVOR")"
      SELECTED_ENTRYPOINT="${FLAVOR_ENTRYPOINTS[$idx]}"
      SELECTED_ENV_FILE="${FLAVOR_ENV_FILES[$idx]}"
      break
    fi
    echo "${C_RED}Invalid selection.${C_RESET} Please enter a number between 1 and ${count}."
  done
}

select_build_type() {
  print_header "Select Web Build Type"
  echo "  1. Release Build"
  echo "  2. Release Build with Source Maps"
  echo "  3. Both"
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-3): " choice
    case "$choice" in
      1)
        BUILD_TYPE="release"
        BUILD_TYPE_LABEL="Release"
        break
        ;;
      2)
        if [ "$SUPPORTS_SOURCE_MAPS" != "true" ]; then
          warn "Installed Flutter CLI does not advertise --source-maps."
        fi
        BUILD_TYPE="source_maps"
        BUILD_TYPE_LABEL="Release with Source Maps"
        break
        ;;
      3)
        if [ "$SUPPORTS_SOURCE_MAPS" != "true" ]; then
          warn "Installed Flutter CLI does not advertise --source-maps."
        fi
        BUILD_TYPE="both"
        BUILD_TYPE_LABEL="Release + Source Maps"
        break
        ;;
      *)
        echo "${C_RED}Invalid selection.${C_RESET} Please enter 1, 2, or 3."
        ;;
    esac
  done
}

prompt_base_href() {
  print_header "Base Href Configuration"
  echo "Press Enter to use the default root path '/', or enter a subpath (e.g. /myapp/)."
  echo ""

  local input
  while true; do
    read -r -p "Base Href [/]: " input
    input="${input:-/}"

    if [[ "$input" == /* ]] && [[ "$input" == */ ]] && [[ "$input" != *" "* ]]; then
      BASE_HREF="$input"
      break
    fi
    echo "${C_RED}Invalid base href.${C_RESET} Value must start and end with '/' and contain no spaces (e.g. '/' or '/myapp/')."
  done
}

display_build_info() {
  print_header "BUILD INFORMATION"
  printf "Flutter Version : %s\n" "$FLUTTER_VERSION"
  printf "Dart Version    : %s\n" "$DART_VERSION"
  echo ""
  printf "App Name        : %s\n" "$APP_DISPLAY_NAME"
  printf "Web Title       : %s\n" "$WEB_TITLE"
  printf "Flavor          : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Entry Point     : %s\n" "$SELECTED_ENTRYPOINT"
  if [ -n "$SELECTED_ENV_FILE" ]; then
    printf "Env Define File : %s\n" "$SELECTED_ENV_FILE"
  elif [ -n "${DART_DEFINES:-}" ]; then
    printf "Env Defines     : custom DART_DEFINES provided\n"
  else
    printf "Env Config      : Entry-point EnvironmentConfig (%s)\n" "$SELECTED_FLAVOR"
  fi
  echo ""
  printf "App Version     : %s\n" "$APP_VERSION_NAME"
  printf "Build Number    : %s\n" "$APP_VERSION_CODE"
  echo ""
  printf "Platform        : Web\n"
  printf "Build Type      : %s\n" "$BUILD_TYPE_LABEL"
  printf "Base Href       : %s\n" "$BASE_HREF"
  printf "Compiler        : Flutter Web Release (JS/CanvasKit, tree-shaken)\n"
  printf "Output          : build/web -> release_builds/web/%s/%s/\n" "$SELECTED_FLAVOR" "$APP_VERSION_FULL"
  echo ""
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
}

confirm_build() {
  print_header "CONFIRM WEB BUILD"
  printf "Flavor       : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Version      : %s\n" "$APP_VERSION_FULL"
  printf "Build Type   : %s\n" "$BUILD_TYPE_LABEL"
  printf "Base Href    : %s\n" "$BASE_HREF"
  echo ""

  local answer
  while true; do
    read -r -p "Are you sure you want to continue? (y/n): " answer
    answer="$(to_lower "$answer")"
    case "$answer" in
      y|yes)
        return 0
        ;;
      n|no)
        echo ""
        warn "Web build cancelled by user. No files were generated."
        exit 0
        ;;
      *)
        echo "${C_RED}Please answer 'y' or 'n'.${C_RESET}"
        ;;
    esac
  done
}

# ------------------------------------------------------------------------------
# Pre-Build Cleanup & Web Preparation
# ------------------------------------------------------------------------------
run_prep_step() {
  local idx="$1"
  local total="$2"
  local label="$3"
  local cmd_desc="$4"
  shift 4

  echo "${C_BLUE}${C_BOLD}[${idx}/${total}]${C_RESET} ${label}..."
  local rc=0
  "$@" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "      ${C_RED}${C_BOLD}FAILED${C_RESET} (exit code: ${rc})" >&2
    error_exit "Preparation step '${label}' failed (command: '${cmd_desc}', exit code: ${rc})."
  fi
  echo "      ${C_GREEN}${C_BOLD}SUCCESS${C_RESET}"
  echo ""
}

check_web_environment() {
  [ -d "${SCRIPT_DIR}/web" ] || return 1
  [ -f "${SCRIPT_DIR}/web/index.html" ] || return 1
  [ -f "${SCRIPT_DIR}/web/manifest.json" ] || return 1
  flutter build web --help >/dev/null 2>&1 || return 1
  flutter doctor
}

prepare_web_build() {
  print_header "WEB BUILD PREPARATION"

  run_prep_step 1 3 "Running Flutter Clean" "flutter clean" \
    flutter clean

  run_prep_step 2 3 "Installing Flutter Dependencies" "flutter pub get" \
    flutter pub get

  run_prep_step 3 3 "Checking Flutter Web Environment" "flutter doctor & web/ validation" \
    check_web_environment

  print_header "STARTING WEB BUILD"
}

# ------------------------------------------------------------------------------
# Build Execution & Verification
# ------------------------------------------------------------------------------
build_common_args() {
  COMMON_ARGS=(
    build web
    --release
    --target "$SELECTED_ENTRYPOINT"
    --base-href "$BASE_HREF"
  )

  if [ -n "$SELECTED_ENV_FILE" ]; then
    COMMON_ARGS+=(--dart-define-from-file="$SELECTED_ENV_FILE")
  fi

  if [ -n "${DART_DEFINES:-}" ]; then
    local def
    for def in $DART_DEFINES; do
      COMMON_ARGS+=(--dart-define="$def")
    done
  fi
}

verify_web_output() {
  [ -d "build/web" ] || error_exit "build/web directory was not created."
  [ -f "build/web/index.html" ] || error_exit "build/web/index.html is missing after build."
}

run_builds() {
  SECONDS=0
  local release_parent="release_builds/web/${SELECTED_FLAVOR}/${APP_VERSION_FULL}"

  RELEASE_DEST=""
  SOURCEMAP_DEST=""
  SOURCEMAP_COUNT=0

  echo ""
  step_msg "[1/5]" "Checking Flutter and Dart..."
  success "Flutter ${FLUTTER_VERSION} | Dart ${DART_VERSION}"

  step_msg "[2/5]" "Validating selected flavor '${SELECTED_FLAVOR}'..."
  [ -f "$SELECTED_ENTRYPOINT" ] || error_exit "Entry point not found: $SELECTED_ENTRYPOINT"
  success "Target '${SELECTED_ENTRYPOINT}' | Base href '${BASE_HREF}'"

  step_msg "[3/5]" "Preparing web build configuration..."
  build_common_args
  success "Release configuration ready"

  if [ "$BUILD_TYPE" = "release" ] || [ "$BUILD_TYPE" = "both" ]; then
    step_msg "[4/5]" "Generating optimized web release (without source maps)..."
    local release_cmd=("${COMMON_ARGS[@]}")
    if [ "$SUPPORTS_NO_SOURCE_MAPS" = "true" ]; then
      release_cmd+=(--no-source-maps)
    fi

    run_checked "flutter ${release_cmd[*]}" flutter "${release_cmd[@]}"
    verify_web_output

    step_msg "[5/5]" "Verifying and copying release build files..."
    RELEASE_DEST="$(copy_web_dir_no_overwrite "build/web" "$release_parent" "release")"
    success "Release build saved to ${RELEASE_DEST}"
  fi

  if [ "$BUILD_TYPE" = "source_maps" ] || [ "$BUILD_TYPE" = "both" ]; then
    if [ "$SUPPORTS_SOURCE_MAPS" != "true" ]; then
      error_exit "Source maps were requested, but the installed Flutter SDK does not support 'flutter build web --source-maps'."
    fi

    step_msg "[4/5]" "Generating web release with source maps..."
    local sm_cmd=("${COMMON_ARGS[@]}" --source-maps)
    run_checked "flutter ${sm_cmd[*]}" flutter "${sm_cmd[@]}"
    verify_web_output

    # Verify source maps were actually generated
    local map_files
    map_files="$(find build/web -type f -name "*.map" 2>/dev/null || true)"
    [ -n "$map_files" ] || error_exit "Build finished, but no JavaScript .map source-map files were generated in build/web/."

    step_msg "[5/5]" "Verifying and separating source maps into release folder..."
    SOURCEMAP_DEST="$(copy_web_dir_no_overwrite "build/web" "$release_parent" "release_with_source_maps")"
    mkdir -p "${SOURCEMAP_DEST}/source_maps" || error_exit "Failed to create ${SOURCEMAP_DEST}/source_maps"

    local m
    SOURCEMAP_COUNT=0
    while IFS= read -r m; do
      [ -n "$m" ] || continue
      mv "$m" "${SOURCEMAP_DEST}/source_maps/" || error_exit "Failed to move source map $m"
      SOURCEMAP_COUNT=$((SOURCEMAP_COUNT + 1))
    done < <(find "$SOURCEMAP_DEST" -maxdepth 2 -type f -name "*.map" 2>/dev/null)

    [ "$SOURCEMAP_COUNT" -gt 0 ] || error_exit "Failed to collect generated source-map files."
    success "Release + source maps (${SOURCEMAP_COUNT} .map file(s)) saved to ${SOURCEMAP_DEST}"
  fi

  BUILD_DURATION_SECONDS="$SECONDS"
}

display_summary() {
  print_header "WEB BUILD COMPLETED"
  printf "Platform      : Web\n"
  printf "Flavor        : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Version       : %s\n" "$APP_VERSION_FULL"
  printf "Build Type    : %s\n" "$BUILD_TYPE_LABEL"

  if [ -n "$RELEASE_DEST" ]; then
    echo ""
    echo "Release Path:"
    echo "  $RELEASE_DEST/"
    echo "  Size: $(human_dir_size "$RELEASE_DEST")"
  fi

  if [ -n "$SOURCEMAP_DEST" ]; then
    echo ""
    echo "Source Maps Build:"
    echo "  $SOURCEMAP_DEST/"
    echo "  Maps Folder : ${SOURCEMAP_DEST}/source_maps/ (${SOURCEMAP_COUNT} file(s))"
    echo "  Size        : $(human_dir_size "$SOURCEMAP_DEST")"
  fi

  echo ""
  echo "Build Status  : ${C_GREEN}${C_BOLD}SUCCESS${C_RESET}"
  printf "Total Duration: %s\n" "$(format_duration "$BUILD_DURATION_SECONDS")"
  echo ""
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
  echo ""
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
main() {
  check_tools_and_flags
  read_pubspec_and_web_metadata
  discover_web_flavors

  select_flavor
  select_build_type
  prompt_base_href
  display_build_info
  confirm_build
  prepare_web_build
  run_builds
  display_summary
}

main "$@"
