default:
    @just --list

# Собрать приложение и ZIP
build:
    sh scripts/build.sh

# Установить приложение и CLI для текущего пользователя
install:
    sh scripts/install.sh

# Установить приложение и CLI для всех пользователей Mac
install-system:
    sh scripts/install.sh --system

# Проверить код, сборку, архив и установку
check: build
    swift test
    xcrun swift-format lint --strict --recursive Package.swift Sources Tests
    sh Tests/cli.sh
    sh scripts/check-package.sh
    sh scripts/check-install.sh
