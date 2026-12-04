# ViComp — common tasks. Run `make` or `make help` for the list.

.DEFAULT_GOAL := help

## help: show this list
help:
	@echo "ViComp targets:"
	@sed -n 's/^## //p' $(MAKEFILE_LIST) | awk -F': ' '{printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}'

## run: build and launch from the terminal (no auto-updates)
run:
	swift run ViComp

## test: run the core tests
test:
	swift test

## app: build build/ViComp.app and build/ViComp.dmg (ad-hoc signed unless SIGN_IDENTITY is set)
app:
	scripts/build-app.sh

## open: build the app bundle and open it
open: app
	open build/ViComp.app

## art: redraw the app icon and DMG background
art:
	scripts/art/build-art.sh

## data: show the local database in Finder
data:
	open -R "$(HOME)/Library/Application Support/ViComp/ViComp.sqlite"

## clean: remove build output
clean:
	rm -rf .build build

.PHONY: help run test app open art data clean
