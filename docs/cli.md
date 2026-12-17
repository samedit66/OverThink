# CLI overthink

После установки используйте `overthink` из PATH или `~/.local/bin/overthink`. Из каталога сборки можно запустить `.build/release/overthink`. Только open требует графического приложения. Имена диаграмм чувствительны к регистру. Если диаграмма одна, --diagram можно опустить. Для неоднозначного имени передайте UUID.

| Команда | Поведение |
|---|---|
| validate FILE | Проверяет модель, ссылки, компоновку и выдаёт предупреждения |
| inspect FILE | Возвращает список диаграмм. У sequence поля nodes и relations считают участников и сообщения, включая вложенные. |
| layout FILE --diagram ID | Сохраняет рассчитанные позиции в исходном файле v3 через ProjectFile. Учитывает блокировку, снимок и неизвестные поля. |
| render FILE --diagram ID --output NEW.png | Выбирает PNG, PDF или SVG по расширению. --margin задаёт поля в пунктах, --transparent убирает фон, --scale задаёт масштаб PNG от значения больше нуля до 16, по умолчанию 2. |
| export FILE --diagram ID --format puml --output NEW.puml | Поддерживает puml, mermaid (mmd), svg, pdf, png. Необязательный --selection принимает UUID одного элемента. |
| export FILE --all --format svg --output NEW_DIRECTORY | Создаёт новую папку с файлами по UUID диаграмм. Сначала готовит результаты во временной папке. |
| open FILE | Просит Launch Services открыть файл в собранном приложении. Успех подтверждает отправку запроса. |
| schema | Печатает JSON Schema v3 без обёртки. |

У layout режим --mode hybrid по умолчанию сохраняет заданные координаты и достраивает отсутствующие. manual при явном вызове тоже заполняет только пропуски. automatic перерассчитывает незакреплённые классы и участников. --selection UUID,UUID ограничивает запись позиций выбранными элементами. При первом сохранении возможно переформатирование JSON.

Файлы экспорта создаются только по свободному пути. GUI и CLI показывают предупреждения об ограничениях текстовой конвертации. Через --json команды кроме schema возвращают объект в stdout. Проверяйте ok, error при сбое и warnings даже при успехе. Код выхода 0 означает успех, 1 — ошибку. Примеры запуска приведены в [README](../README.md).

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
