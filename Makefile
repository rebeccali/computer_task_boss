VERSION ?= 1.0.0

.PHONY: build test app launch-check package release install stage run clean

build: app

test:
	./scripts/run-tests.sh

app:
	VERSION=$(VERSION) ./scripts/build-app.sh

launch-check: app
	./scripts/launch-check.sh

package:
	VERSION=$(VERSION) ./scripts/package-release.sh

release:
	@if [ "$(origin VERSION)" = "file" ]; then echo "Set a version, e.g. make release VERSION=0.1.0"; exit 1; fi
	VERSION=$(VERSION) ./scripts/publish-release.sh

install: app
	./scripts/install.sh

stage: app
	./scripts/stage-update.sh

run: app
	open "dist/Task Boss.app"

clean:
	rm -rf .build dist
