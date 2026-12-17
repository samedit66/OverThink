# OverThink

**Редактор диаграмм, от которого не возникает головная боль.**

Работает на macOS, позволяет создавать Use Case, Class и Sequence диаграммы. Заряжен цитатами Дмитрия Васильевича Литовкина и Сычева Олега Александровича.

В комплекте есть CLI и skill для AI-агентов.

## Требования

Для сборки из исходников

- macOS 26+ на Apple Silicon
- Xcode со Swift 6.4+
- Git
- [just](https://github.com/casey/just) (`brew install just`)

## Установка

### Попросите своего AI-агента

Скопируйте сообщение в чат с агентом.

```text
Установи OverThink из https://github.com/samedit66/OverThink для текущего пользователя.
Следуй docs/installation.md. Установи приложение, CLI и skill для работы с диаграммами.
Запусти overthink doctor и сообщи результат.
```

### Самостоятельно

```sh
git clone https://github.com/samedit66/OverThink.git
cd OverThink
just install
open "$HOME/Applications/OverThink.app"
```

Готовые сборки можно скачать из [GitHub Releases](https://github.com/samedit66/OverThink/releases/latest). Для установки приложения вместе с CLI и skill выполните `sh install.sh` из распакованного каталога. [Подробнее об установке и удалении](docs/installation.md).

## Скриншоты

### Начало работы

Создайте новый проект или откройте существующий. Если не знаете, с чего начать, вдохновитесь цитатой.

![Стартовый экран OverThink с цитатой и кнопками создания и открытия проекта](docs/images/welcome.png)

### Редактирование диаграммы классов

Выберите диаграмму слева и нажмите на класс на холсте. В инспекторе справа можно изменить его имя, атрибуты и методы.

![Диаграмма «Группировка» с выбранным классом SelectionStore и открытым инспектором](docs/images/class-editor.png)

## Документация

- [Установка и удаление](docs/installation.md)
- [Руководство пользователя](docs/user-guide.md)
- [Командная строка](docs/cli.md)
- [Работа с AI-агентами](docs/agents.md)
- [Формат проекта](docs/document-format.md)
- [Разработка и релизы](docs/development.md)
