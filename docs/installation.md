# Установка OverThink

Для macOS 26+ на Apple Silicon. Устанавливайте от обычного пользователя. Если установка уже есть, сначала проверьте `command -v overthink` и `overthink --version`. Обновляйте в том же каталоге, предварительно закрыв приложение.

## Из GitHub Releases

Скачайте `OverThink-<версия>-macos-arm64.zip` из [последнего релиза](https://github.com/samedit66/OverThink/releases/latest). Если опубликована контрольная сумма, скачайте рядом соответствующий файл .sha256 и проверьте его командой `shasum -a 256 -c имя_файла.sha256`. В распакованном каталоге OverThink выполните `sh install.sh`. Установятся приложение, CLI и skill без Xcode и just. Если нужен только редактор, можно перетащить OverThink.app в «Программы».

Подпись ad hoc, без нотариального заверения Apple. Если macOS блокирует первый запуск, проверьте источник загрузки и следуйте [инструкции Apple](https://support.apple.com/ru-ru/102445) только для доверенной копии.

## Сборка из исходников

Нужны macOS 26+ на Apple Silicon, Git, [just](https://just.systems/) (`brew install just`) и Xcode со Swift 6.4+. Откройте Xcode один раз для установки компонентов.

```sh
git clone https://github.com/samedit66/OverThink.git
cd OverThink
just install
open "$HOME/Applications/OverThink.app"
```

Скрипт собирает релиз, подписывает приложение локально и устанавливает его в `~/Applications`. Команда `~/.local/bin/overthink` ведёт к CLI внутри приложения. Папка с исходниками после установки не нужна. Чтобы пользоваться командой без полного пути, добавьте следующую строку в `~/.zshrc`, если каталога ещё нет в PATH, и откройте новый терминал.

```sh
export PATH="$HOME/.local/bin:$PATH"
```

## Проверка

```sh
overthink --version
overthink doctor
overthink schema document > /dev/null
```

Если агент выполняет установку, проверь архитектуру (`uname -m`) и систему (`sw_vers -productVersion`). Используй готовый ZIP, если он доступен и пользователь не просил сборку. Иначе проверь `xcodebuild -version`, `swift --version`, `git --version` и `just --version`, затем собери из исходников. При конфликте skill сохрани существующие файлы и сообщи точный путь. Проверь [подключение skill](agents.md) и сообщи результат диагностики.

## Обновление и удаление

Для обновления из ZIP повторите установку с новой версией. Для удаления выполните `sh uninstall.sh` из распакованного архива. Для системного варианта у обоих скриптов есть флаг `--system`. Если вы только перетащили приложение в «Программы», переместите его в корзину.

### Управление установкой из исходников

| Действие | Для себя | Для всех пользователей |
|---|---|---|
| Установка | `just install` | `just install-system` |
| Повторная установка | `just reinstall` | `just reinstall-system` |
| Удаление | `just uninstall` | `just uninstall-system` |

Закройте приложение перед заменой или удалением. Для обновления выполните `git pull --ff-only` и повторите установку. Системные команды используют sudo для работы с `/Applications` и `/usr/local/bin`. Проекты, настройки и черновики сохраняются.

`just build` создаёт `.build/OverThink.app` и ZIP без установки. Для переносного запуска CLI из ZIP оставьте `./overthink` рядом с OverThink_overthink.bundle.

При системной установке приложение и CLI общие. Ссылка на skill создаётся для пользователя, запустившего установку. Остальные пользователи могут выполнить `overthink skill install` в своих учётных записях и `overthink skill uninstall` перед удалением приложения. Запускайте установщик без префикса sudo.
