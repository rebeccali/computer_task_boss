VERSION ?= 1.0.0

.PHONY: build test app package install run clean

build: app

test:
	./scripts/run-tests.sh

app:
	VERSION=$(VERSION) ./scripts/build-app.sh

package:
	VERSION=$(VERSION) ./scripts/package-release.sh

install: app
	./scripts/install.sh

run: app
	open "dist/Task Boss.app"

clean:
	rm -rf .build dist
