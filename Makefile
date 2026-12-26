APP      = dist/Paneler.app
CONTENTS = $(APP)/Contents

# Caps how much SwiftPM compiles at once: -j limits build tasks, and
# -Xswiftc -j limits the compiler processes each module starts. Uncapped
# builds ran a 24 GB Mac out of memory. CI runs uncapped on its own machine.
# Override with `make test SWIFT_JOBS=`.
ifdef CI
SWIFT_JOBS ?=
else
SWIFT_JOBS ?= -j 4 -Xswiftc -j2
endif

# One SwiftPM build or test at a time on this machine, across projects: the
# lock is the same file betterlink's Makefile takes, so a Paneler build and a
# betterlink build on one Mac wait for each other. /usr/bin/lockf ships with
# macOS; it says when it has to wait, then waits. Override with
# `make test SWIFTPM_LOCK=`.
LOCKFILE = /tmp/betterlink-swiftpm.lock
SWIFTPM_LOCK ?= $(if $(wildcard /usr/bin/lockf),{ /usr/bin/lockf -k -t 0 $(LOCKFILE) true 2>/dev/null || echo "Waiting for another SwiftPM build to finish ($(LOCKFILE))..." >&2; } && /usr/bin/lockf -k $(LOCKFILE))

# The certificate a local build is signed with (scripts/sign.sh): a Developer
# ID Application identity from the keychain, by its SHA-1 hash. macOS then
# matches the build by bundle id and team, as it does the release, so the
# build keeps its Accessibility permission across rebuilds. None, or CI,
# leaves it ad hoc signed. Override with `make build DEV_SIGN_IDENTITY=`.
ifdef CI
DEV_SIGN_IDENTITY ?=
else
DEV_SIGN_IDENTITY ?= $(eval DEV_SIGN_IDENTITY := $(shell security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Developer ID Application: ' | awk '{print $$2}'))$(DEV_SIGN_IDENTITY)
endif

# With only the Command Line Tools (no Xcode), swift-testing sits outside
# SwiftPM's default search paths. Point it there; with Xcode this adds nothing.
DEVELOPER_DIR ?= $(shell xcode-select -p 2>/dev/null)
CLT_FRAMEWORKS = $(DEVELOPER_DIR)/Library/Developer/Frameworks
ifeq ($(DEVELOPER_DIR)$(wildcard $(CLT_FRAMEWORKS)/Testing.framework),/Library/Developer/CommandLineTools$(CLT_FRAMEWORKS)/Testing.framework)
SWIFT_TEST_FLAGS ?= -Xswiftc -F -Xswiftc $(CLT_FRAMEWORKS) -Xlinker -F -Xlinker $(CLT_FRAMEWORKS) \
	-Xlinker -rpath -Xlinker $(CLT_FRAMEWORKS) -Xlinker -rpath -Xlinker $(DEVELOPER_DIR)/Library/Developer/usr/lib
endif

# The SDK, for the link. Swift 6.4's build system links with the toolchain's
# clang and hands it the SDK as --sysroot, but clang reads the SDK's version
# only from -isysroot (or SDKROOT, which that build system doesn't pass on).
# Without it the app says it was built with the macOS 15 SDK, its deployment
# target, and macOS runs it as such an old app (in betterlink's local builds, drags
# never started).
LINK_SDK = -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc $(shell xcrun --show-sdk-path 2>/dev/null)

.PHONY: tokens tour skill icon cli build test test-cli test-live install clean

# Regenerates the Swift design tokens and DESIGN.md's token block from
# Design/tokens.json (the design system). `make test` checks they are current
# and readable.
tokens:
	python3 scripts/gen-tokens.py

# Regenerates the tour's Swift registry from Tour/tour.json and checks that
# the tour covers the app (docs/tour.md).
tour:
	python3 scripts/gen-tour.py

# Checks the agent skill (skills/paneler/SKILL.md) against the command line.
skill:
	python3 scripts/gen-skill.py --check

test:
	python3 scripts/gen-skill.py --self-test
	python3 scripts/gen-skill.py --check
	python3 scripts/gen-changelog.py --self-test
	./scripts/release-version.sh --self-test
	python3 scripts/gen-tokens.py --check
	python3 scripts/gen-tour.py --check
	python3 scripts/check-tour-pr.py --self-test
	python3 scripts/e2e_motion.py --self-test
	$(SWIFTPM_LOCK) swift test $(SWIFT_JOBS) $(SWIFT_TEST_FLAGS)

# The paneler command (cli/), compiled with Bun into one executable that ships
# inside the app at Contents/Helpers/paneler. Apple silicon only, like the app.
cli:
	cd cli && bun install --frozen-lockfile
	cd cli && bunx tsc -p .
	cd cli && PANELER_VERSION=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' ../Info.plist) && \
	  bun build --compile --target=bun-darwin-arm64 \
	    --define "process.env.PANELER_VERSION=\"$$PANELER_VERSION\"" \
	    src/bin.ts --outfile ../.build/paneler-cli

# The CLI's own tests, against a stand-in for the app's socket. Runs on Linux too.
test-cli:
	cd cli && bun install --frozen-lockfile && bunx tsc -p . && bun test

# The built app moving real windows (scripts/e2e-live.py). Needs a logged-in
# Mac with Accessibility allowed for the build; CONTRIBUTING.md says how.
test-live: build
	python3 scripts/e2e-live.py

icon:
	rm -rf .build/AppIcon.iconset
	mkdir -p .build/AppIcon.iconset
	$(SWIFTPM_LOCK) swiftc -O scripts/make-icon.swift -o .build/make-icon
	for s in 16 32 128 256 512; do \
	  .build/make-icon .build/AppIcon.iconset/icon_$${s}x$${s}.png $$s; \
	  .build/make-icon .build/AppIcon.iconset/icon_$${s}x$${s}@2x.png $$((s*2)); \
	done
	iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns

build: icon cli
	# Only the versions Package.resolved pins: a tag moved upstream fails the
	# build instead of being built in.
	$(SWIFTPM_LOCK) swift build -c release --only-use-versions-from-resolved-file $(SWIFT_JOBS) $(LINK_SDK)
	rm -rf $(APP)
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Helpers $(CONTENTS)/Resources $(CONTENTS)/Frameworks
	cp .build/release/Paneler $(CONTENTS)/MacOS/Paneler
	# Linked with the SDK's version, not the deployment target's (LINK_SDK above).
	@v=$$(vtool -show-build $(CONTENTS)/MacOS/Paneler | awk '$$1 == "minos" {m = $$2} $$1 == "sdk" {s = $$2} END {print m, s}'); \
	  if [ "$${v% *}" = "$${v#* }" ]; then echo "Paneler says it was built with the macOS $${v#* } SDK, its deployment target (LINK_SDK in the Makefile)" >&2; exit 1; fi
	# Sparkle (updates) ships in Contents/Frameworks; ditto keeps its symlinks.
	ditto "$$(swift build -c release --show-bin-path)/Sparkle.framework" $(CONTENTS)/Frameworks/Sparkle.framework
	install_name_tool -add_rpath @executable_path/../Frameworks $(CONTENTS)/MacOS/Paneler
	cp Info.plist $(CONTENTS)/Info.plist
	# Only release builds (scripts/release.sh sets UPDATES=1) keep the update
	# key, so a local build never updates itself into a release.
	if [ "$(UPDATES)" != 1 ]; then /usr/libexec/PlistBuddy -c 'Set :SUPublicEDKey ""' $(CONTENTS)/Info.plist; fi
	cp .build/AppIcon.icns $(CONTENTS)/Resources/AppIcon.icns
	cp LICENSE $(CONTENTS)/Resources/LICENSE
	# Open at login, which also reopens Paneler if it crashes (KeepAlive).
	mkdir -p $(CONTENTS)/Library/LaunchAgents
	cp packaging/launchd/com.wkoutre.perch.keepalive.plist $(CONTENTS)/Library/LaunchAgents/
	# The agent skill Install Skill writes for coding agents (AgentSkill).
	mkdir -p $(CONTENTS)/Resources/skills/paneler
	cp skills/paneler/SKILL.md $(CONTENTS)/Resources/skills/paneler/SKILL.md
	# What changed in each release, read from git history (scripts/gen-changelog.py):
	# the Changelog page and `paneler changelog list` show it.
	python3 scripts/gen-changelog.py --out $(CONTENTS)/Resources/changelog.json
	cp .build/paneler-cli $(CONTENTS)/Helpers/paneler
	codesign --force --sign - $(CONTENTS)/Helpers/paneler
	codesign --force --sign - $(APP)
	# A local build with a certificate is signed with it too; release.sh
	# (UPDATES=1) signs releases itself.
	if [ "$(UPDATES)" != 1 ] && [ -n "$(DEV_SIGN_IDENTITY)" ]; then scripts/sign.sh "$(DEV_SIGN_IDENTITY)"; fi
	@echo "Built $(APP)"

# Copies the app to /Applications and opens it.
install: build
	-pkill -x Paneler
	rm -rf /Applications/Paneler.app
	cp -R $(APP) /Applications/Paneler.app
	open /Applications/Paneler.app

clean:
	rm -rf .build dist
