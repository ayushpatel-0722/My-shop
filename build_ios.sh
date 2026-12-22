#!/usr/bin/env bash
# ==============================================================================
# Flutter iOS Release Build Automation Script
# Supports macOS (Bash 3.2+).
# Dynamically detects Xcode schemes, flavors, entry points, bundle IDs,
# signing settings, and version info from pubspec.yaml and ios/Runner.xcodeproj.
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
# Project Root & Platform Check
# ------------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || error_exit "Failed to change directory to $SCRIPT_DIR."

[ "$(uname -s)" = "Darwin" ] || error_exit "iOS builds require macOS (Darwin)."
[ -f "pubspec.yaml" ] || error_exit "pubspec.yaml not found. Run this script from the Flutter project root."
[ -d "ios/Runner.xcworkspace" ] || error_exit "ios/Runner.xcworkspace not found. Run 'flutter pub get' and 'pod install' in ios/."
[ -d "ios/Runner.xcodeproj/xcshareddata/xcschemes" ] || error_exit "No shared Xcode schemes found in ios/Runner.xcodeproj/xcshareddata/xcschemes."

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
      awk -v s="$1" 'BEGIN { print toupper(substr(s, 1, 1)) substr(s, 2) }'
      ;;
  esac
}

sanitize_filename() {
  printf '%s' "$1" | tr ' /:' '_' | tr -cd 'A-Za-z0-9._-'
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

human_path_size() {
  local path="$1"
  if [ -f "$path" ]; then
    local bytes
    bytes="$(wc -c < "$path" | tr -d '[:space:]')"
    human_bytes "$bytes"
  elif [ -d "$path" ]; then
    local kb
    kb="$(du -sk "$path" 2>/dev/null | awk '{print $1}')"
    if [ -n "$kb" ]; then
      human_bytes $((kb * 1024))
    else
      echo "N/A"
    fi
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

copy_artifact_no_overwrite() {
  local src="$1"
  local dest_dir="$2"
  local base_name="$3"

  mkdir -p "$dest_dir" || error_exit "Failed to create directory: $dest_dir"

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

  cp -R "$src" "$target" || error_exit "Failed to copy '$src' to '$target'."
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
check_tools() {
  command -v flutter >/dev/null 2>&1 || error_exit "Flutter CLI is not installed or not in PATH."
  command -v xcodebuild >/dev/null 2>&1 || error_exit "xcodebuild not found. Install Xcode and Command Line Tools."
  command -v pod >/dev/null 2>&1 || error_exit "CocoaPods ('pod') not found. Install CocoaPods before building iOS."

  local flutter_out
  flutter_out="$(flutter --version 2>/dev/null || true)"
  FLUTTER_VERSION="$(printf '%s\n' "$flutter_out" | awk '/^Flutter / { print $2; exit }')"
  DART_VERSION="$(printf '%s\n' "$flutter_out" | awk '/Dart / { for (i=1; i<=NF; i++) if ($i=="Dart") { print $(i+1); exit } }')"
  FLUTTER_VERSION="${FLUTTER_VERSION:-Unknown}"
  DART_VERSION="${DART_VERSION:-Unknown}"

  XCODE_VERSION="$(xcodebuild -version 2>/dev/null | awk '/^Xcode / { print $2; exit }')"
  XCODE_VERSION="${XCODE_VERSION:-Unknown}"

  POD_VERSION="$(pod --version 2>/dev/null | head -n 1 || true)"
  POD_VERSION="${POD_VERSION:-Unknown}"
}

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

discover_ios_flavors() {
  FLAVOR_IDS=()
  FLAVOR_SCHEMES=()
  FLAVOR_CONFIGS=()
  FLAVOR_ENTRYPOINTS=()

  local scheme_file scheme_name cfg_name entry_file
  for scheme_file in ios/Runner.xcodeproj/xcshareddata/xcschemes/*.xcscheme; do
    [ -f "$scheme_file" ] || continue
    scheme_name="$(basename "$scheme_file" .xcscheme)"

    # Skip base template scheme when flavor schemes exist
    if [ "$scheme_name" = "Runner" ]; then
      continue
    fi

    # Extract ArchiveAction buildConfiguration from the xcscheme
    cfg_name="$(awk -F'"' '/<ArchiveAction/,/<\/ArchiveAction>/ { if ($0 ~ /buildConfiguration/) { print $2; exit } }' "$scheme_file")"
    cfg_name="${cfg_name:-Release-${scheme_name}}"

    if [ -f "lib/main_${scheme_name}.dart" ]; then
      entry_file="lib/main_${scheme_name}.dart"
    elif [ -f "lib/main.dart" ]; then
      entry_file="lib/main.dart"
    else
      error_exit "No Dart entry point found for scheme '$scheme_name' (expected lib/main_${scheme_name}.dart or lib/main.dart)."
    fi

    FLAVOR_IDS+=("$scheme_name")
    FLAVOR_SCHEMES+=("$scheme_name")
    FLAVOR_CONFIGS+=("$cfg_name")
    FLAVOR_ENTRYPOINTS+=("$entry_file")
  done

  # Fallback to Runner if no flavor schemes exist
  if [ "${#FLAVOR_IDS[@]}" -eq 0 ] && [ -f "ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme" ]; then
    FLAVOR_IDS+=("Runner")
    FLAVOR_SCHEMES+=("Runner")
    FLAVOR_CONFIGS+=("Release")
    FLAVOR_ENTRYPOINTS+=("lib/main.dart")
  fi

  [ "${#FLAVOR_IDS[@]}" -gt 0 ] || error_exit "No buildable Xcode schemes found in ios/Runner.xcodeproj/xcshareddata/xcschemes/."
}

inspect_xcode_build_settings() {
  local settings
  settings="$(xcodebuild -workspace ios/Runner.xcworkspace -scheme "$SELECTED_SCHEME" -configuration "$SELECTED_CONFIGURATION" -showBuildSettings 2>/dev/null || true)"

  BUNDLE_ID="$(printf '%s\n' "$settings" | awk -F' = ' '/^[[:space:]]*PRODUCT_BUNDLE_IDENTIFIER = / { print $2; exit }')"
  APP_DISPLAY_NAME="$(printf '%s\n' "$settings" | awk -F' = ' '/^[[:space:]]*APP_DISPLAY_NAME = / { print $2; exit }')"
  CODE_SIGN_STYLE="$(printf '%s\n' "$settings" | awk -F' = ' '/^[[:space:]]*CODE_SIGN_STYLE = / { print $2; exit }')"
  DEVELOPMENT_TEAM="$(printf '%s\n' "$settings" | awk -F' = ' '/^[[:space:]]*DEVELOPMENT_TEAM = / { print $2; exit }')"
  CODE_SIGN_IDENTITY="$(printf '%s\n' "$settings" | awk -F' = ' '/^[[:space:]]*CODE_SIGN_IDENTITY = / { print $2; exit }')"

  # Fallback for APP_DISPLAY_NAME if xcconfig didn't expose it via showBuildSettings
  if [ -z "${APP_DISPLAY_NAME:-}" ]; then
    local xcconfig_cap
    xcconfig_cap="$(awk -v s="$SELECTED_FLAVOR" 'BEGIN { print toupper(substr(s, 1, 1)) substr(s, 2) }')"
    if [ -f "ios/Flutter/${xcconfig_cap}-Release.xcconfig" ]; then
      APP_DISPLAY_NAME="$(awk -F= '/^APP_DISPLAY_NAME=/ { print $2; exit }' "ios/Flutter/${xcconfig_cap}-Release.xcconfig")"
    fi
  fi

  BUNDLE_ID="${BUNDLE_ID:-com.example.megabaskethub}"
  APP_DISPLAY_NAME="${APP_DISPLAY_NAME:-$PUBSPEC_NAME}"
  CODE_SIGN_STYLE="${CODE_SIGN_STYLE:-Automatic}"

  if [ -n "${DEVELOPMENT_TEAM:-}" ]; then
    SIGNING_SUMMARY="${CODE_SIGN_STYLE} (Team: ${DEVELOPMENT_TEAM})"
  else
    SIGNING_SUMMARY="${CODE_SIGN_STYLE} (Xcode project / default team)"
  fi
}

# ------------------------------------------------------------------------------
# Interactive Selection
# ------------------------------------------------------------------------------
select_flavor() {
  print_header "Flutter iOS Build Tool"
  echo "${C_BOLD}Select Build Flavor:${C_RESET}"
  echo ""

  local count="${#FLAVOR_IDS[@]}"
  local i
  for ((i = 0; i < count; i++)); do
    local fid="${FLAVOR_IDS[$i]}"
    local label
    label="$(flavor_display_name "$fid")"
    printf "  %d. %-14s ${C_DIM}(scheme: %s, config: %s, target: %s)${C_RESET}\n" \
      $((i + 1)) "$label" "${FLAVOR_SCHEMES[$i]}" "${FLAVOR_CONFIGS[$i]}" "${FLAVOR_ENTRYPOINTS[$i]}"
  done
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-${count}): " choice
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$count" ]; then
      local idx=$((choice - 1))
      SELECTED_FLAVOR="${FLAVOR_IDS[$idx]}"
      SELECTED_FLAVOR_LABEL="$(flavor_display_name "$SELECTED_FLAVOR")"
      SELECTED_SCHEME="${FLAVOR_SCHEMES[$idx]}"
      SELECTED_CONFIGURATION="${FLAVOR_CONFIGS[$idx]}"
      SELECTED_ENTRYPOINT="${FLAVOR_ENTRYPOINTS[$idx]}"
      break
    fi
    echo "${C_RED}Invalid selection.${C_RESET} Please enter a number between 1 and ${count}."
  done
}

select_build_type() {
  print_header "Select iOS Build Type"
  echo "  1. Archive (.xcarchive)"
  echo "  2. Release Testing (.ipa)"
  echo "  3. Both (Archive + Release Testing)"
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-3): " choice
    case "$choice" in
      1)
        BUILD_TYPE="archive"
        BUILD_TYPE_LABEL="Archive"
        break
        ;;
      2)
        BUILD_TYPE="ipa"
        BUILD_TYPE_LABEL="Release Testing (.ipa)"
        break
        ;;
      3)
        BUILD_TYPE="both"
        BUILD_TYPE_LABEL="Archive + Release Testing"
        break
        ;;
      *)
        echo "${C_RED}Invalid selection.${C_RESET} Please enter 1, 2, or 3."
        ;;
    esac
  done
}

select_export_method() {
  EXPORT_METHOD="ad-hoc"
  if [ "$BUILD_TYPE" = "archive" ]; then
    return 0
  fi

  print_header "Select IPA Export Method"
  echo "  1. ad-hoc             ${C_DIM}(Internal release testing - default)${C_RESET}"
  echo "  2. development        ${C_DIM}(Development testing devices)${C_RESET}"
  echo "  3. app-store-connect  ${C_DIM}(App Store / TestFlight distribution)${C_RESET}"
  echo ""

  local choice
  while true; do
    read -r -p "Enter your choice (1-3, default 1): " choice
    choice="${choice:-1}"
    case "$choice" in
      1) EXPORT_METHOD="ad-hoc"; break ;;
      2) EXPORT_METHOD="development"; break ;;
      3) EXPORT_METHOD="app-store-connect"; break ;;
      *) echo "${C_RED}Invalid selection.${C_RESET} Please enter 1, 2, or 3." ;;
    esac
  done
}

display_build_info() {
  print_header "BUILD INFORMATION"
  printf "Flutter Version : %s\n" "$FLUTTER_VERSION"
  printf "Dart Version    : %s\n" "$DART_VERSION"
  printf "Xcode Version   : %s\n" "$XCODE_VERSION"
  printf "CocoaPods       : %s\n" "$POD_VERSION"
  echo ""
  printf "App Name        : %s\n" "$APP_DISPLAY_NAME"
  printf "Bundle ID       : %s\n" "$BUNDLE_ID"
  echo ""
  printf "Flavor          : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Scheme          : %s\n" "$SELECTED_SCHEME"
  printf "Configuration   : %s\n" "$SELECTED_CONFIGURATION"
  printf "Entry Point     : %s\n" "$SELECTED_ENTRYPOINT"
  printf "Signing         : %s\n" "$SIGNING_SUMMARY"
  echo ""
  printf "App Version     : %s\n" "$APP_VERSION_NAME"
  printf "Build Number    : %s\n" "$APP_VERSION_CODE"
  echo ""
  printf "Build Type      : %s\n" "$BUILD_TYPE_LABEL"
  if [ "$BUILD_TYPE" != "archive" ]; then
    printf "Export Method   : %s\n" "$EXPORT_METHOD"
  fi
  printf "Release Folder  : release_builds/ios/%s/%s/\n" "$SELECTED_FLAVOR" "$APP_VERSION_FULL"
  echo ""
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
}

confirm_build() {
  print_header "CONFIRM IOS BUILD"
  printf "Flavor      : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Version     : %s\n" "$APP_VERSION_FULL"
  printf "Build Type  : %s\n" "$BUILD_TYPE_LABEL"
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
        warn "iOS build cancelled by user. No files were generated."
        exit 0
        ;;
      *)
        echo "${C_RED}Please answer 'y' or 'n'.${C_RESET}"
        ;;
    esac
  done
}

# ------------------------------------------------------------------------------
# ExportOptions Resolution
# ------------------------------------------------------------------------------
prepare_export_plist() {
  TEMP_EXPORT_PLIST=""
  if [ -f "ExportOptions.plist" ] && [ "$EXPORT_METHOD" = "ad-hoc" ]; then
    EXPORT_PLIST_PATH="ExportOptions.plist"
    return 0
  fi

  TEMP_EXPORT_PLIST="$(mktemp -t export_options_XXXXXX.plist)"
  cat > "$TEMP_EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>${EXPORT_METHOD}</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>compileBitcode</key>
	<false/>
	<key>stripSwiftSymbols</key>
	<true/>
	<key>thinning</key>
	<string>&lt;none&gt;</string>
</dict>
</plist>
EOF
  EXPORT_PLIST_PATH="$TEMP_EXPORT_PLIST"
}

cleanup_temp_files() {
  if [ -n "${TEMP_EXPORT_PLIST:-}" ] && [ -f "$TEMP_EXPORT_PLIST" ]; then
    rm -f "$TEMP_EXPORT_PLIST"
  fi
}
trap cleanup_temp_files EXIT

# ------------------------------------------------------------------------------
# Pre-Build Cleanup & iOS Preparation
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

prep_ios_remove_pods() {
  local pods_dir="${SCRIPT_DIR}/ios/Pods"
  [ "$pods_dir" = "${SCRIPT_DIR}/ios/Pods" ] || return 1
  [ -d "${SCRIPT_DIR}/ios" ] || return 1
  rm -rf "$pods_dir"
}

prep_ios_remove_podfile_lock() {
  local lock_file="${SCRIPT_DIR}/ios/Podfile.lock"
  [ "$lock_file" = "${SCRIPT_DIR}/ios/Podfile.lock" ] || return 1
  [ -d "${SCRIPT_DIR}/ios" ] || return 1
  rm -f "$lock_file"
}

prep_ios_pod_install() {
  if ! command -v pod >/dev/null 2>&1; then
    echo "CocoaPods ('pod') is not installed. Install it with: brew install cocoapods (or sudo gem install cocoapods)." >&2
    return 1
  fi
  [ -f "${SCRIPT_DIR}/ios/Podfile" ] || {
    echo "ios/Podfile not found in ${SCRIPT_DIR}/ios." >&2
    return 1
  }
  (
    cd "${SCRIPT_DIR}/ios" || exit 1
    pod install
  ) || return $?
  [ -d "${SCRIPT_DIR}/ios/Pods" ] && [ -f "${SCRIPT_DIR}/ios/Podfile.lock" ]
}

prep_ios_clean_derived_data() {
  if [ -z "${HOME:-}" ] || [ ! -d "$HOME" ]; then
    echo "HOME directory is not set or invalid." >&2
    return 1
  fi
  local derived_dir="${HOME}/Library/Developer/Xcode/DerivedData"
  case "$derived_dir" in
    "${HOME}/Library/Developer/Xcode/DerivedData") ;;
    *) return 1 ;;
  esac

  if [ ! -d "$derived_dir" ]; then
    echo "      DerivedData directory not found; skipping."
    return 0
  fi

  find "$derived_dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
}

verify_ios_environment() {
  echo "  Verifying iOS environment:"
  xcodebuild -version || error_exit "Xcode is unavailable. Install Xcode and Command Line Tools (xcode-select --install)."
  if ! command -v pod >/dev/null 2>&1; then
    error_exit "CocoaPods is unavailable. Install it with: brew install cocoapods (or sudo gem install cocoapods)."
  fi
  echo "CocoaPods $(pod --version)"
  flutter doctor || error_exit "flutter doctor failed during iOS environment verification."
  echo ""
}

prepare_ios_build() {
  print_header "iOS BUILD PREPARATION"

  run_prep_step 1 6 "Running Flutter Clean" "flutter clean" \
    flutter clean

  run_prep_step 2 6 "Installing Flutter Dependencies" "flutter pub get" \
    flutter pub get

  run_prep_step 3 6 "Removing Existing Pods" "rm -rf ios/Pods" \
    prep_ios_remove_pods

  run_prep_step 4 6 "Removing Podfile.lock" "rm -f ios/Podfile.lock" \
    prep_ios_remove_podfile_lock

  run_prep_step 5 6 "Installing CocoaPods" "cd ios && pod install" \
    prep_ios_pod_install

  run_prep_step 6 6 "Cleaning Xcode DerivedData" "Clean ~/Library/Developer/Xcode/DerivedData/" \
    prep_ios_clean_derived_data

  verify_ios_environment
  print_header "STARTING iOS BUILD"
}

# ------------------------------------------------------------------------------
# Build Execution
# ------------------------------------------------------------------------------
run_builds() {
  SECONDS=0
  local safe_app_name
  safe_app_name="$(sanitize_filename "$APP_DISPLAY_NAME")"
  [ -n "$safe_app_name" ] || safe_app_name="Runner"

  local debug_info_dir="build/debug-info/ios-${SELECTED_FLAVOR}"
  local release_base="release_builds/ios/${SELECTED_FLAVOR}/${APP_VERSION_FULL}"
  local archive_release_dir="${release_base}/archive"
  local ipa_release_dir="${release_base}/ipa"

  local work_archive="build/ios/archive/${safe_app_name}-${SELECTED_FLAVOR}.xcarchive"
  local work_ipa_dir="build/ios/ipa-${SELECTED_FLAVOR}"

  ARCHIVE_DEST=""
  IPA_DEST=""
  ARCHIVE_STATUS="SKIPPED"
  IPA_STATUS="SKIPPED"

  echo ""
  step_msg "[1/5]" "Checking Flutter and Xcode environment..."
  success "Flutter ${FLUTTER_VERSION} | Xcode ${XCODE_VERSION} | CocoaPods ${POD_VERSION}"

  step_msg "[2/5]" "Validating selected flavor '${SELECTED_FLAVOR}'..."
  [ -f "$SELECTED_ENTRYPOINT" ] || error_exit "Entry point not found: $SELECTED_ENTRYPOINT"
  success "Scheme '${SELECTED_SCHEME}' | Config '${SELECTED_CONFIGURATION}' | Bundle ID '${BUNDLE_ID}'"

  if [ "$BUILD_TYPE" = "archive" ] || [ "$BUILD_TYPE" = "both" ]; then
    step_msg "[3/5]" "Preparing iOS release build..."
    run_checked \
      "flutter build ios --config-only --release --flavor $SELECTED_FLAVOR -t $SELECTED_ENTRYPOINT" \
      flutter build ios --config-only --release \
      --flavor "$SELECTED_FLAVOR" \
      -t "$SELECTED_ENTRYPOINT" \
      --obfuscate \
      --split-debug-info="$debug_info_dir"

    step_msg "[4/5]" "Generating Xcode archive (.xcarchive)..."
    mkdir -p "$(dirname "$work_archive")"
    rm -rf "$work_archive"

    run_checked \
      "xcodebuild archive -workspace ios/Runner.xcworkspace -scheme $SELECTED_SCHEME -configuration $SELECTED_CONFIGURATION -archivePath $work_archive" \
      xcodebuild archive \
      -workspace ios/Runner.xcworkspace \
      -scheme "$SELECTED_SCHEME" \
      -configuration "$SELECTED_CONFIGURATION" \
      -destination "generic/platform=iOS" \
      -archivePath "$work_archive"

    [ -d "$work_archive" ] || error_exit "Archive command finished, but .xcarchive was not created at $work_archive."
    ARCHIVE_DEST="$(copy_artifact_no_overwrite "$work_archive" "$archive_release_dir" "${safe_app_name}.xcarchive")"
    ARCHIVE_STATUS="SUCCESS"
    success "Archive saved to $ARCHIVE_DEST"

    if [ "$BUILD_TYPE" = "both" ]; then
      step_msg "[5/5]" "Exporting IPA from archive (method: ${EXPORT_METHOD})..."
      prepare_export_plist
      rm -rf "$work_ipa_dir"
      mkdir -p "$work_ipa_dir"

      run_checked \
        "xcodebuild -exportArchive -archivePath $work_archive -exportPath $work_ipa_dir -exportOptionsPlist $EXPORT_PLIST_PATH" \
        xcodebuild -exportArchive \
        -archivePath "$work_archive" \
        -exportPath "$work_ipa_dir" \
        -exportOptionsPlist "$EXPORT_PLIST_PATH" \
        -allowProvisioningUpdates

      local found_ipa
      found_ipa="$(find "$work_ipa_dir" -maxdepth 2 -type f -name "*.ipa" | head -n 1 || true)"
      [ -n "$found_ipa" ] && [ -f "$found_ipa" ] || error_exit "IPA export completed, but no .ipa file was found in $work_ipa_dir."

      IPA_DEST="$(copy_artifact_no_overwrite "$found_ipa" "$ipa_release_dir" "${safe_app_name}.ipa")"
      IPA_STATUS="SUCCESS"
      success "IPA saved to $IPA_DEST"
    else
      step_msg "[5/5]" "IPA export skipped (Archive-only selected)."
    fi
  else
    step_msg "[3/5]" "Preparing Flutter iOS release & IPA build..."
    prepare_export_plist

    step_msg "[4/5]" "Skipping standalone archive copy (Release Testing selected)."
    step_msg "[5/5]" "Building and exporting .ipa (method: ${EXPORT_METHOD})..."
    run_checked \
      "flutter build ipa --release --flavor $SELECTED_FLAVOR -t $SELECTED_ENTRYPOINT --export-options-plist=$EXPORT_PLIST_PATH" \
      flutter build ipa --release \
      --flavor "$SELECTED_FLAVOR" \
      -t "$SELECTED_ENTRYPOINT" \
      --export-options-plist="$EXPORT_PLIST_PATH" \
      --obfuscate \
      --split-debug-info="$debug_info_dir"

    local found_ipa
    found_ipa="$(find build/ios/ipa -maxdepth 2 -type f -name "*.ipa" 2>/dev/null | head -n 1 || true)"
    [ -n "$found_ipa" ] && [ -f "$found_ipa" ] || error_exit "flutter build ipa finished, but no .ipa file was found in build/ios/ipa/."

    IPA_DEST="$(copy_artifact_no_overwrite "$found_ipa" "$ipa_release_dir" "${safe_app_name}.ipa")"
    IPA_STATUS="SUCCESS"
    success "IPA saved to $IPA_DEST"
  fi

  BUILD_DURATION_SECONDS="$SECONDS"
}

display_summary() {
  print_header "BUILD COMPLETED"
  printf "Platform       : iOS\n"
  printf "Flavor         : %s (%s)\n" "$SELECTED_FLAVOR_LABEL" "$SELECTED_FLAVOR"
  printf "Version        : %s\n" "$APP_VERSION_FULL"
  printf "Bundle ID      : %s\n" "$BUNDLE_ID"

  if [ -n "$ARCHIVE_DEST" ]; then
    echo ""
    echo "Archive:"
    echo "  $ARCHIVE_DEST"
    echo "  Size: $(human_path_size "$ARCHIVE_DEST")"
  fi

  if [ -n "$IPA_DEST" ]; then
    echo ""
    echo "IPA:"
    echo "  $IPA_DEST"
    echo "  Size: $(human_path_size "$IPA_DEST")"
  fi

  echo ""
  if [ "$ARCHIVE_STATUS" != "SKIPPED" ]; then
    printf "Archive Status : %s\n" "$ARCHIVE_STATUS"
  fi
  if [ "$IPA_STATUS" != "SKIPPED" ]; then
    printf "IPA Status     : %s\n" "$IPA_STATUS"
  fi
  printf "Total Duration : %s\n" "$(format_duration "$BUILD_DURATION_SECONDS")"
  echo ""
  echo "${C_CYAN}${C_BOLD}========================================${C_RESET}"
  echo ""
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
main() {
  check_tools
  read_pubspec_metadata
  discover_ios_flavors

  select_flavor
  inspect_xcode_build_settings
  select_build_type
  select_export_method
  display_build_info
  confirm_build
  prepare_ios_build
  run_builds
  display_summary
}

main "$@"
