# Copyright 2021-present The Atlas Authors. All rights reserved.
# Copyright 2026-present The StepSecurity Authors. All rights reserved.
# This source code is licensed under the Apache 2.0 license found
# in the LICENSE file in the root directory of this source tree.

BUILD_DATE  = $(shell date -u +"%Y-%m-%dT%H:%M:%SZ")
VERSION     = $(shell cat VERSION.txt)
COMMIT     ?= $(shell git rev-parse --short HEAD)
FULL_COMMIT = $(shell git rev-parse HEAD)
MAJOR_VER   = $(shell echo "$(VERSION)" | cut -d. -f1)
LDFLAGS    = "-s -w -X main.version=${VERSION} -X main.commit=${COMMIT}"

BINARY_NAME  = atlas-action
ATLAS_BIN_LINUX_AMD64 = $(BINARY_NAME)-linux-amd64
ATLAS_BIN_LINUX_ARM64 = $(BINARY_NAME)-linux-arm64

.PHONY: install
install:
	go install -ldflags $(LDFLAGS) ./cmd/atlas-action

.PHONY: atlas-action
atlas-action: $(ATLAS_BIN_LINUX_AMD64)
	cp $(ATLAS_BIN_LINUX_AMD64) $(BINARY_NAME)

.PHONY: test
test:
	@OUTPUT=$$(./atlas-action --version); \
	echo "$$OUTPUT" | grep -iq "$(VERSION)" && echo "Version=$$OUTPUT" || (echo "unexpected output: $$OUTPUT, expected to include: $(VERSION)"; exit 1)

$(BINARY_NAME)-linux-%:
	GOOS=linux GOARCH=$* go build -o $@ -ldflags $(LDFLAGS) ./cmd/atlas-action

.PHONY: release
release:
	@LATEST_VERSION=$$(gh release view --json tagName -q '.tagName' || echo "none"); \
	if [ "$$LATEST_VERSION" = "$(VERSION)" ]; then \
		echo "Latest release is already $(VERSION). No action needed."; \
		if [ ! -z "$$GITHUB_OUTPUT" ]; then \
			echo "status=exists" >> "$$GITHUB_OUTPUT"; \
		fi; \
	else \
		echo "Creating new release for version $(VERSION)"; \
		git fetch --force --tags origin; \
		if git rev-parse "$(VERSION)" >/dev/null 2>&1; then \
			tag_commit=$$(git rev-list -n 1 "$(VERSION)"); \
			if [ "$$tag_commit" != "$(FULL_COMMIT)" ]; then \
				echo "Tag $(VERSION) already exists at $$tag_commit, expected $(FULL_COMMIT)." >&2; \
				exit 1; \
			fi; \
		else \
			git tag -a "$(VERSION)" "$(FULL_COMMIT)" -m "release: $(VERSION)"; \
			git push origin "refs/tags/$(VERSION)"; \
		fi; \
		if [ "$$LATEST_VERSION" = "none" ]; then \
			gh release create "$(VERSION)" --verify-tag --generate-notes; \
		else \
			gh release create "$(VERSION)" \
				--verify-tag \
				--notes-start-tag="$$LATEST_VERSION" --generate-notes; \
		fi; \
		echo "Updating major version tag to $(MAJOR_VER)"; \
		git tag -fa "$(MAJOR_VER)" -m "release: update $(MAJOR_VER) tag"; \
		git push origin "$(MAJOR_VER)" --force; \
		if [ ! -z "$$GITHUB_OUTPUT" ]; then \
			echo "status=created" >> "$$GITHUB_OUTPUT"; \
		fi; \
	fi

.PHONY: manifest
manifest: gitlab-manifest orb-manifest
	go run -tags manifest ./cmd/gen github-manifest
	go run -tags manifest ./cmd/gen teamcity-template -o teamcity -v $(VERSION)

.PHONY: gitlab-manifest
gitlab-manifest: $(ATLAS_BIN_LINUX_AMD64) $(ATLAS_BIN_LINUX_ARM64)
	go run -tags manifest ./cmd/gen gitlab-template -o gitlab -v $(VERSION) \
		--sha256 linux-amd64=$$(sha256sum $(ATLAS_BIN_LINUX_AMD64) | cut -d' ' -f1) \
		--sha256 linux-arm64=$$(sha256sum $(ATLAS_BIN_LINUX_ARM64) | cut -d' ' -f1)

.PHONY: orb-manifest
orb-manifest:
	go run -tags manifest ./cmd/gen orb-template -o orb -v $(VERSION)
