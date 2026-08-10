.PHONY: build-cli build-universal build-app install test clean

build-cli: build-universal

build-universal:
	./scripts/build-universal.sh

build-app:
	./scripts/build-app.sh

install:
	./scripts/install.sh

test:
	swift test

clean:
	swift package clean
	rm -rf .build/Herald.app .build/universal
