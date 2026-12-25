default:
    @just --list

setup:
    @sh scripts/setup.sh

build:
    sh scripts/build.sh

install:
    sh scripts/install.sh

update:
    sh scripts/update.sh

install-system:
    sh scripts/install.sh --system

reinstall: install

reinstall-system: install-system

uninstall:
    sh scripts/uninstall.sh

uninstall-system:
    sh scripts/uninstall.sh --system

format:
    xcrun swift-format format --in-place --recursive Package.swift Sources Tests

lint:
    xcrun swift-format lint --strict --recursive Package.swift Sources Tests

test:
    swift test

check: lint test build
    sh Tests/cli.sh
    sh scripts/check-package.sh
    sh scripts/check-install.sh
    sh scripts/check-update.sh

clean:
    rm -rf .build

release version:
    @sh scripts/release.sh {{quote(version)}}
