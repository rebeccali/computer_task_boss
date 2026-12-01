VERSION ?= 1.0.0

.PHONY: build test app launch-check package install stage run clean

build: app

test:
	./scripts/run-tests.sh

app:
	VERSION=$(VERSION) ./scripts/build-app.sh

launch-check: app
	./scripts/launch-check.sh

package:
	VERSION=$(VERSION) ./scripts/package-release.sh

install: app
	./scripts/install.sh

stage: app
	./scripts/stage-update.sh

run: app
	open "dist/Task Boss.app"

clean:
	rm -rf .build dist
