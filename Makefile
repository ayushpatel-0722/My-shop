# Common project commands. Run `make help` to list them.
.DEFAULT_GOAL := help

FLUTTER ?= flutter
DART    ?= dart
DEVICE  ?=
D       := $(if $(DEVICE),-d $(DEVICE),)

.PHONY: help setup get l10n run run-uat run-prod run-mock web format format-check analyze test coverage check clean \
        build-apk build-apk-uat build-apk-prod build-appbundle build-aab-uat build-aab-prod \
        build-web build-web-uat build-web-prod build-ios-uat build-ios-prod \
        functions-install functions-deploy rules-deploy

help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z_-]+:.*##/ {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

setup: get functions-install ## Install all dependencies (Flutter + Cloud Functions)

get: ## Fetch Flutter packages
	$(FLUTTER) pub get

l10n: ## Regenerate localization classes from lib/app/l10n/*.arb
	$(FLUTTER) gen-l10n

run: ## Run the app against Firebase (DEVICE=<id> to pick a device)
	$(FLUTTER) run $(D)

run-uat: ## Run the UAT flavor
	$(FLUTTER) run $(D) --flavor uat -t lib/main_uat.dart

run-prod: ## Run the PROD flavor
	$(FLUTTER) run $(D) --flavor prod -t lib/main_prod.dart

run-mock: ## Run with the in-memory mock repository (no Firebase needed)
	$(FLUTTER) run $(D) --dart-define=USE_MOCK_DATA=true

web: ## Run in Chrome on port 8080
	$(FLUTTER) run -d chrome --web-port 8080

format: ## Format Dart code
	$(DART) format lib test

format-check: ## Fail if Dart code is not formatted
	$(DART) format --output=none --set-exit-if-changed lib test

analyze: ## Static analysis
	$(FLUTTER) analyze

test: ## Run all tests
	$(FLUTTER) test

coverage: ## Run tests with coverage (output: coverage/lcov.info)
	$(FLUTTER) test --coverage

check: format-check analyze test ## Everything CI should run

clean: ## Remove build artifacts and re-fetch packages
	$(FLUTTER) clean
	$(FLUTTER) pub get

build-apk: ## Build release APK (default UAT)
	$(FLUTTER) build apk --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat

build-apk-uat: ## Build obfuscated UAT release APK
	$(FLUTTER) build apk --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat

build-apk-prod: ## Build obfuscated PROD release APK
	$(FLUTTER) build apk --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/android-prod

build-appbundle: ## Build release Android App Bundle (default UAT)
	$(FLUTTER) build appbundle --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat

build-aab-uat: ## Build obfuscated UAT release App Bundle
	$(FLUTTER) build appbundle --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/android-uat

build-aab-prod: ## Build obfuscated PROD release App Bundle
	$(FLUTTER) build appbundle --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/android-prod

build-web: ## Build release web bundle (default UAT, no source maps)
	$(FLUTTER) build web --release -t lib/main_uat.dart --no-source-maps

build-web-uat: ## Build UAT release web bundle (no source maps)
	$(FLUTTER) build web --release -t lib/main_uat.dart --no-source-maps

build-web-prod: ## Build PROD release web bundle (no source maps)
	$(FLUTTER) build web --release -t lib/main_prod.dart --no-source-maps

build-ios-uat: ## Build obfuscated UAT release iOS IPA
	$(FLUTTER) build ipa --release --flavor uat -t lib/main_uat.dart --obfuscate --split-debug-info=build/debug-info/ios-uat

build-ios-prod: ## Build obfuscated PROD release iOS IPA
	$(FLUTTER) build ipa --release --flavor prod -t lib/main_prod.dart --obfuscate --split-debug-info=build/debug-info/ios-prod

functions-install: ## Install Cloud Functions dependencies
	cd functions && npm install

functions-deploy: ## Deploy Cloud Functions
	firebase deploy --only functions

rules-deploy: ## Deploy Firestore/Realtime DB/Storage rules and indexes
	firebase deploy --only firestore,database,storage
