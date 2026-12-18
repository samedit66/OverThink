# CLI overthink

После установки используйте `overthink` из PATH или `~/.local/bin/overthink`. Из каталога сборки можно запустить `.build/release/overthink`. Команда open запускает графическое приложение, doctor проверяет его наличие. Имена диаграмм чувствительны к регистру. Если диаграмма одна, --diagram можно опустить. Для неоднозначного имени передайте UUID.

| Команда | Поведение |
|---|---|
| --version | Печатает версию OverThink из сборки |
| doctor | Проверяет приложение, разрешение команды через PATH, наличие схемы, комплектного skill и ссылки на него. Код 1 при неполной установке. |
| skill path | Печатает путь к каталогу комплектного skill |
| skill install | Подключает skill текущему пользователю в `~/.agents/skills/overthink` |
| skill uninstall | Удаляет только ссылку на skill этой копии OverThink |
| validate FILE | Проверяет модель, ссылки, компоновку и выдаёт предупреждения |
| inspect FILE | Возвращает список диаграмм. У sequence поля nodes и relations считают участников и сообщения, включая вложенные. |
| layout FILE --diagram ID | Сохраняет рассчитанные позиции в исходном файле v4 через ProjectFile. Учитывает блокировку, снимок и неизвестные поля. |
| render FILE --diagram ID --output NEW.png | Выбирает PNG, PDF или SVG по расширению. --margin задаёт поля в пунктах, --transparent убирает фон, --scale задаёт масштаб PNG от значения больше нуля до 16, по умолчанию 2. |
| export FILE --diagram ID --format puml --output NEW.puml | Поддерживает puml, mermaid (mmd), svg, pdf, png. Необязательный --selection принимает UUID одного элемента. |
| export FILE --all --format svg --output NEW_DIRECTORY | Создаёт новую папку с файлами по UUID диаграмм. Сначала готовит результаты во временной папке. |
| open FILE | Просит Launch Services открыть файл в собранном приложении. Успех подтверждает отправку запроса. |
| schema | Печатает JSON Schema v4 без обёртки. |

У `inspect --json` есть список `containers` с UUID рамок. Поле `intersections` в ответах inspect и validate суммирует обнаруженные пересечения отрезков связей классов. Одна связь может пересечь несколько других и дать одно предупреждение.

```sh
overthink scope project.ot --id "$class" --package model.entities
overthink scope project.ot --id "$inner" --owner "$outer"
overthink layout project.ot --diagram Model --mode automatic --packages --nesting linked
overthink fold project.ot --id "$container" --state collapsed
```

Команда scope с `--root` снимает владельца и пакет. Для раскрытия укажите `--state expanded`. Ключ `--packages` требует automatic без частичного выделения. Варианты `--nesting` — qualified, linked и inline. PlantUML экспортирует вложенные пакеты, Mermaid сообщает о потерях. Свёрнутые пакеты в текстовом экспорте раскрываются.

У layout режим --mode hybrid по умолчанию сохраняет заданные координаты и достраивает отсутствующие. manual оставляет координаты без изменений. automatic перерассчитывает незакреплённые классы и участников. --selection UUID,UUID ограничивает запись позиций выбранными элементами. При первом сохранении возможно переформатирование JSON.

Файлы экспорта создаются только по свободному пути. GUI и CLI показывают предупреждения об ограничениях текстовой конвертации. Через --json команды работы с проектами возвращают объект в stdout. Проверяйте ok, error при сбое и warnings даже при успехе. Код выхода 0 означает успех, 1 — ошибку. Служебные команды установки выводят текст без --json.

## Изменение проекта

Команды меняют существующий файл через ProjectFile. Идентификаторы узлов доступны в inspect --json в diagrams[].elements.

```sh
overthink add-diagram Demo.ot --kind useCase --name Shop
overthink add Demo.ot --diagram Shop --kind system --name Store --x 220 --y 0
overthink add Demo.ot --diagram Shop --kind actor --name Customer --x 0 --y 100
overthink add Demo.ot --diagram Shop --kind useCase --name Checkout --x 300 --y 100
overthink inspect Demo.ot --json
overthink connect Demo.ot --diagram Shop --kind association --from "$actor" --to "$checkout"
overthink rename Demo.ot --id "$checkout" --name Purchase
```

Переменные actor и checkout обозначают UUID из inspect. Для класса рамку создаёт add с видом package. PlantUML передаёт границы и связи. Mermaid представляет варианты использования в виде flowchart. Текстовые форматы не сохраняют полные сценарии.

## Пример из корня репозитория после just build

[Login.ot](../Examples/Login.ot) — пример общей модели для Auth и Sign in. [Domain.ot](../Examples/Domain.ot) — старый формат v1. Для экспериментов с записью сделайте копию.

```sh
cli=.build/release/overthink
demo=$(mktemp -d)
cp Examples/Login.ot "$demo/Example.ot"
"$cli" inspect "$demo/Example.ot" --json
"$cli" layout "$demo/Example.ot" --diagram Auth
"$cli" validate "$demo/Example.ot" --json
"$cli" render "$demo/Example.ot" --diagram "Sign in" --output "$demo/Flow.png"
"$cli" export "$demo/Example.ot" --all --format svg --output "$demo/diagrams"
echo "$demo"
```
