#!/usr/bin/env bash
# ==============================================================================
# Flutter Android Release Build Automation Script
# Supports macOS (Bash 3.2+) and Linux (Bash 4+).
# Dynamically detects flavors, entry points, package IDs, and app versions
# from pubspec.yaml and android/app/build.gradle(.kts).
# ==============================================================================

set -u
set -o pipefail

# ------------------------------------------------------------------------------
# Colors & Formatting (disabled automatically if stdout is not a TTY)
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
  echo "${C_CYAN}${C_BOLD}====================================${C_RESET}"
  printf "${C_CYAN}${C_BOLD}  %s${C_RESET}\n" "$title"
  echo "${C_CYAN}${C_BOLD}====================================${C_RESET}"
  echo ""
}

info() {
  echo "${C_BLUE}[INFO]${C_RESET} $1"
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

GRADLE_FILE=""
if [ -f "android/app/build.gradle.kts" ]; then
  GRADLE_FILE="android/app/build.gradle.kts"
elif [ -f "android/app/build.gradle" ]; then
  GRADLE_FILE="android/app/build.gradle"
else
  error_exit "Neither android/app/build.gradle.kts nor android/app/build.gradle was found."
fi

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
    *)
      # Capitalize first letter portably (Bash 3.2 safe)
      awk -v s="$1" 'BEGIN { print toupper(substr(s, 1, 1)) substr(s, 2) }'
      ;;
  esac
}

human_file_size() {
  local file="$1"
  if [ ! -f "$file" ]; then
    echo "N/A"
    return
  fi
  local bytes
  bytes="$(wc -c < "$file" | tr -d '[:space:]')"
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

# Copy artifact without overwriting existing files of the same version.
copy_without_overwrite() {
  local src="$1"
  local dest_dir="$2"
  local base_name="$3" # e.g. app-release.apk

  mkdir -p "$dest_dir" || error_exit "Failed to create output directory: $dest_dir"

  local name_no_ext="${base_name%.*}"
  local ext="${base_name##*.}"
  local target="${dest_dir}/${base_name}"

  if [ -e "$target" ]; then
    local counter=1
    while [ -e "${dest_dir}/${name_no_ext}_${counter}.${ext}" ]; do
      counter=$((counter + 1))
    done
    target="${dest_dir}/${name_no_ext}_${counter}.${ext}"
  fi

  cp "$src" "$target" || error_exit "Failed to copy $src to $target"
  printf '%s' "$target"
}

# ------------------------------------------------------------------------------
# Metadata & Dynamic Flavor Parsing
# ------------------------------------------------------------------------------
read_pubspec_metadata() {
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
}

read_flutter_versions() {
  local version_out
  version_out="$(flutter --version 2>/dev/null || true)"
  FLUTTER_VERSION="$(printf '%s\n' "$version_out" | awk '/^Flutter / { print $2; exit }')"
  DART_VERSION="$(printf '%s\n' "$version_out" | awk '/Dart / { for (i=1; i<=NF; i++) if ($i=="Dart") { print $(i+1); exit } }')"
  FLUTTER_VERSION="${FLUTTER_VERSION:-Unknown}"
  DART_VERSION="${DART_VERSION:-Unknown}"
}

read_gradle_config() {
  BASE_APP_ID="$(awk '
    /defaultConfig[[:space:]]*\{/ { in_dc=1 }
    in_dc && /applicationId[[:space:]]*=|applicationId[[:space:]]+/ {
      line=$0
      gsub(/.*applicationId[[:space:]]*=?[[:space:]]*["'\'']/, "", line)
      gsub(/["'\''].*/, "", line)
      print line
      exit
    }
    in_dc && /^[[:space:]]*\}/ { in_dc=0 }
  ' "$GRADLE_FILE")"

  if [ -z "$BASE_APP_ID" ]; then
    BASE_APP_ID="$(awk '
      /namespace[[:space:]]*=?/ {
        line=$0
        gsub(/.*namespace[[:space:]]*=?[[:space:]]*["'\'']/, "", line)
        gsub(/["'\''].*/, "", line)
        print line
        exit
      }
    ' "$GRADLE_FILE")"
  fi
  BASE_APP_ID="${BASE_APP_ID:-Unknown}"

  # Parse productFlavors block (supports Kotlin DSL create("name") and Groovy name { })
  FLAVOR_IDS=()
  FLAVOR_APP_NAMES=()
  FLAVOR_APP_IDS=()
  FLAVOR_ENTRYPOINTS=()

  local parsed_lines
  parsed_lines="$(awk '
    function trim(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
    /productFlavors[[:space:]]*\{/ { in_pf=1; pf_depth=1; next }
    in_pf {
      # Track brace depth for productFlavors block
      opens = gsub(/\{/, "{", $0)
      closes = gsub(/\}/, "}", $0)

      if (cur_flavor == "") {
        # Match Kotlin DSL: create("uat") {
        if ($0 ~ /create\(["'\''][A-Za-z0-9_-]+["'\'']\)/) {
          f=$0
          gsub(/.*create\(["'\'']/, "", f)
          gsub(/["'\''].*/, "", f)
          cur_flavor=f
          cur_app_name=""
          cur_suffix=""
          cur_appid=""
          fl_depth=opens - closes
        } else if ($0 ~ /^[[:space:]]*[A-Za-z0-9_-]+[[:space:]]*\{/) {
          # Match Groovy DSL: uat {
          f=$0
          gsub(/\{.*/, "", f)
          cur_flavor=trim(f)
          cur_app_name=""
          cur_suffix=""
          cur_appid=""
          fl_depth=opens - closes
        }
      } else {
        fl_depth += opens - closes

        # Skip commented lines
        line_trimmed = trim($0)
        if (substr(line_trimmed, 1, 2) != "//") {
          if ($0 ~ /resValue\([^)]*"app_name"/) {
            an=$0
            gsub(/.*"app_name"[[:space:]]*,[[:space:]]*["'\'']/, "", an)
            gsub(/["'\''].*/, "", an)
            cur_app_name=an
          }
          if ($0 ~ /applicationIdSuffix[[:space:]]*=|applicationIdSuffix[[:space:]]+/) {
            sf=$0
            gsub(/.*applicationIdSuffix[[:space:]]*=?[[:space:]]*["'\'']/, "", sf)
            gsub(/["'\''].*/, "", sf)
            cur_suffix=sf
          }
          if ($0 ~ /applicationId[[:space:]]*=|applicationId[[:space:]]+/) {
            aid=$0
            gsub(/.*applicationId[[:space:]]*=?[[:space:]]*["'\'']/, "", aid)
            gsub(/["'\''].*/, "", aid)
            cur_appid=aid
          }
        }

        if (fl_depth <= 0) {
          print cur_flavor "|" cur_app_name "|" cur_suffix "|" cur_appid
          cur_flavor=""
        }
      }

      pf_depth += opens - closes
      if (pf_depth <= 0) {
        in_pf=0
      }
    }
  ' "$GRADLE_FILE")"

  [ -n "$parsed_lines" ] || error_exit "No productFlavors found in $GRADLE_FILE."

  local line fid faname fsuffix faid resolved_id entry_file
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    IFS='|' read -r fid faname fsuffix faid <<< "$line"

    if [ -n "$faid" ]; then
      resolved_id="$faid"
    elif [ -n "$fsuffix" ]; then
      resolved_id="${BASE_APP_ID}${fsuffix}"
    else
      resolved_id="$BASE_APP_ID"
    fi

    if [ -f "lib/main_${fid}.dart" ]; then
      entry_file="lib/main_${fid}.dart"
    elif [ -f "lib/main.dart" ]; then
      entry_file="lib/main.dart"
    else
      error_exit "No entry point found for flavor '$fid' (expected lib/main_${fid}.dart or lib/main.dart)."
    fi

    FLAVOR_IDS+=("$fid")
    FLAVOR_APP_NAMES+=("${faname:-$PUBSPEC_NAME}")
    FLAVOR_APP_IDS+=("$resolved_id")
    FLAVOR_ENTRYPOINTS+=("$entry_file")
  done <<< "$parsed_lines"
}

# ------------------------------------------------------------------------------
# Interactive Prompts
# ------------------------------------------------------------------------------
select_flavor() {
  print_header "Flutter Android Build Tool"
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
      SELECTED_APP_NAME="${FLAVOR_APP_NAMES[$idx]}"
      SELECTED_PACKAGE_NAME="${FLAVOR_APP_IDS[$idx]}"
      SELECTED_ENTRYPOINT="${FLAVOR_ENTRYPOINTS[$idx]}"
      break
    fi
    echo "${C_RED}Invalid selection.${C_RESET} Please enter a number between 1 and ${count}."
  done
}

select_build_type() {
  print_header "Select Build Type"
  echo "  1. APK"
  echo "  2. AAB (Android App Bundle)"
  echo "  3. Both APK + AAB"
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-3): " choice
    case "$choice" in
      1)
        BUILD_TYPE="apk"
        BUILD_TYPE_LABEL="APK"
        break
        ;;
      2)
        BUILD_TYPE="aab"
        BUILD_TYPE_LABEL="AAB"
        break
        ;;
      3)
        BUILD_TYPE="both"
        BUILD_TYPE_LABEL="APK + AAB"
        break
        ;;
      *)
        echo "${C_RED}Invalid selection.${C_RESET} Please enter 1, 2, or 3."
        ;;
    esac
  done
}

display_build_info() {
  print_header "BUILD INFORMATION"
  printf "Flutter Version : %s\n" "$FLUTTER_VERSION"
  printf "Dart Version    : %s\n" "$DART_VERSION"
  echo ""
  printf "App Name        : %s\n" "$SELECTED_APP_NAME"
  printf "Package Name    : %s\n" "$SELECTED_PACKAGE_NAME"
  echo ""
  printf "Flavor          : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Entry Point     : %s\n" "$SELECTED_ENTRYPOINT"
  printf "App Version     : %s\n" "$APP_VERSION_NAME"
  printf "Build Number    : %s\n" "$APP_VERSION_CODE"
  echo ""
  printf "Build Type      : %s\n" "$BUILD_TYPE_LABEL"
  printf "Release Folder  : release_builds/%s/%s/\n" "$SELECTED_FLAVOR" "$APP_VERSION_FULL"
  echo ""
  echo "${C_CYAN}${C_BOLD}====================================${C_RESET}"
  echo ""
}

confirm_build() {
  local answer
  while true; do
    read -r -p "Are you sure you want to generate this build? (y/n): " answer
    answer="$(to_lower "$answer")"
    case "$answer" in
      y|yes)
        return 0
        ;;
      n|no)
        echo ""
        warn "Build cancelled by user. No files were generated."
        exit 0
        ;;
      *)
        echo "${C_RED}Please answer 'y' or 'n'.${C_RESET}"
        ;;
    esac
  done
}

# ------------------------------------------------------------------------------
# Pre-Build Cleanup & Android Preparation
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

check_android_environment() {
  [ -d "${SCRIPT_DIR}/android" ] || return 1
  [ -x "${SCRIPT_DIR}/android/gradlew" ] || return 1
  [ -f "${SCRIPT_DIR}/android/app/build.gradle.kts" ] || [ -f "${SCRIPT_DIR}/android/app/build.gradle" ] || return 1
  flutter doctor
}

prepare_android_build() {
  print_header "ANDROID BUILD PREPARATION"

  run_prep_step 1 3 "Running Flutter Clean" "flutter clean" \
    flutter clean

  run_prep_step 2 3 "Installing Flutter Dependencies" "flutter pub get" \
    flutter pub get

  run_prep_step 3 3 "Checking Android Environment" "flutter doctor & Gradle check" \
    check_android_environment

  print_header "STARTING ANDROID BUILD"
}

# ------------------------------------------------------------------------------
# Build Execution & Artifact Collection
# ------------------------------------------------------------------------------
resolve_apk_path() {
  local expected="build/app/outputs/flutter-apk/app-${SELECTED_FLAVOR}-release.apk"
  if [ -f "$expected" ]; then
    printf '%s' "$expected"
    return 0
  fi
  local fallback
  fallback="$(find build/app/outputs/flutter-apk -maxdepth 1 -type f -name "*${SELECTED_FLAVOR}*release*.apk" 2>/dev/null | head -n 1 || true)"
  if [ -n "$fallback" ] && [ -f "$fallback" ]; then
    printf '%s' "$fallback"
    return 0
  fi
  return 1
}

resolve_aab_path() {
  local expected="build/app/outputs/bundle/${SELECTED_FLAVOR}Release/app-${SELECTED_FLAVOR}-release.aab"
  if [ -f "$expected" ]; then
    printf '%s' "$expected"
    return 0
  fi
  local fallback
  fallback="$(find build/app/outputs/bundle -type f -name "*${SELECTED_FLAVOR}*release*.aab" 2>/dev/null | head -n 1 || true)"
  if [ -n "$fallback" ] && [ -f "$fallback" ]; then
    printf '%s' "$fallback"
    return 0
  fi
  return 1
}

run_builds() {
  SECONDS=0
  local debug_info_dir="build/debug-info/android-${SELECTED_FLAVOR}"
  local release_dir="release_builds/${SELECTED_FLAVOR}/${APP_VERSION_FULL}"

  GENERATED_APK_SRC=""
  GENERATED_APK_DEST=""
  GENERATED_AAB_SRC=""
  GENERATED_AAB_DEST=""

  echo ""
  if [ "$BUILD_TYPE" = "apk" ] || [ "$BUILD_TYPE" = "both" ]; then
    info "Building release APK for flavor '${SELECTED_FLAVOR}'..."
    if ! flutter build apk --release --flavor "$SELECTED_FLAVOR" -t "$SELECTED_ENTRYPOINT" --obfuscate --split-debug-info="$debug_info_dir"; then
      error_exit "Release APK build failed for flavor '${SELECTED_FLAVOR}'."
    fi

    GENERATED_APK_SRC="$(resolve_apk_path)" || error_exit "APK build succeeded, but output APK was not found in build/app/outputs/flutter-apk/."
    GENERATED_APK_DEST="$(copy_without_overwrite "$GENERATED_APK_SRC" "$release_dir" "app-release.apk")"
    success "APK built and copied to ${GENERATED_APK_DEST}"
    echo ""
  fi

  if [ "$BUILD_TYPE" = "aab" ] || [ "$BUILD_TYPE" = "both" ]; then
    info "Building release AAB for flavor '${SELECTED_FLAVOR}'..."
    if ! flutter build appbundle --release --flavor "$SELECTED_FLAVOR" -t "$SELECTED_ENTRYPOINT" --obfuscate --split-debug-info="$debug_info_dir"; then
      error_exit "Release AAB build failed for flavor '${SELECTED_FLAVOR}'."
    fi

    GENERATED_AAB_SRC="$(resolve_aab_path)" || error_exit "AAB build succeeded, but output AAB was not found in build/app/outputs/bundle/."
    GENERATED_AAB_DEST="$(copy_without_overwrite "$GENERATED_AAB_SRC" "$release_dir" "app-release.aab")"
    success "AAB built and copied to ${GENERATED_AAB_DEST}"
    echo ""
  fi

  BUILD_DURATION_SECONDS="$SECONDS"
}

display_summary() {
  print_header "BUILD COMPLETED"
  printf "Flavor       : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Version      : %s\n" "$APP_VERSION_FULL"
  printf "Build Type   : %s\n" "$BUILD_TYPE_LABEL"
  printf "Duration     : %s\n" "$(format_duration "$BUILD_DURATION_SECONDS")"

  if [ -n "$GENERATED_APK_SRC" ]; then
    echo ""
    echo "${C_BOLD}APK:${C_RESET}"
    echo "  Build Output : $GENERATED_APK_SRC"
    echo "  Release Copy : $GENERATED_APK_DEST"
    echo "  File Size    : $(human_file_size "$GENERATED_APK_DEST")"
  fi

  if [ -n "$GENERATED_AAB_SRC" ]; then
    echo ""
    echo "${C_BOLD}AAB:${C_RESET}"
    echo "  Build Output : $GENERATED_AAB_SRC"
    echo "  Release Copy : $GENERATED_AAB_DEST"
    echo "  File Size    : $(human_file_size "$GENERATED_AAB_DEST")"
  fi

  echo ""
  echo "Status       : ${C_GREEN}${C_BOLD}SUCCESS${C_RESET}"
  echo ""
  echo "${C_CYAN}${C_BOLD}====================================${C_RESET}"
  echo ""
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
main() {
  read_pubspec_metadata
  read_flutter_versions
  read_gradle_config

  select_flavor
  select_build_type
  display_build_info
  confirm_build
  prepare_android_build
  run_builds
  display_summary
}

main "$@"
