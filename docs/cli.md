# CLI OverThink

Поддерживается .ot v4. Версия протокола операций — 1. Команды запускаются из PATH или из .build/release. Для пути с пробелами используйте кавычки. Выбор диаграммы через --diagram принимает UUID или точное имя. Если диаграмма одна, селектор можно опустить. Для неоднозначного имени нужен UUID.

## Начало работы

```sh
overthink --version
overthink doctor --json
overthink schema capabilities
overthink schema document
overthink schema operations
overthink schema responses
overthink project create Demo.ot --name Demo
overthink project inspect Demo.ot --json
```

Команда schema возвращает саму схему. Для проектных команд --json выдаёт компактный JSON в stdout. Успех обозначается ok=true. Проверяйте warnings даже при успехе. Ревизия — SHA-256 канонического документа, идентификатор записи истории — UUID. Одинаковое содержимое может встречаться в нескольких записях. Текущую ревизию можно передать в --revision для одиночной правки или в baseRevision для пакета.

В ответах на изменения result описывает пути, вид правки и значения до и после. refs связывает временные имена с UUID. Без явного --ref создание обычно возвращает refs.created. applied=false означает предварительный просмотр либо предложение. Поле proposal содержит UUID предложения. Коды выхода 0, 1, 2 и 3 означают успех, ошибку операции, ошибку вызова и конфликт или недоступную сессию. При ошибке смотрите error.code, error.message и error.retryable. После тайм-аута проверьте фактическое состояние перед повтором.

## Одна задача за одну запись

Сохраните следующий JSON в plan.json. Для существующего проекта добавьте строку baseRevision из project inspect.

```json
{
  "version": 1,
  "summary": "Добавить клиент и сервис",
  "operations": [
    {"op":"diagram.create","type":"class","name":"API","ref":"d"},
    {"op":"element.create","diagram":{"ref":"d"},"type":"class","name":"Client","ref":"a"},
    {"op":"element.create","diagram":{"ref":"d"},"type":"class","name":"Server","ref":"b"},
    {"op":"member.create","owner":{"ref":"b"},"type":"operation","name":"start"},
    {"op":"relation.create","diagram":{"ref":"d"},"type":"association","from":{"ref":"a"},"to":{"ref":"b"}}
  ]
}
```

```sh
overthink apply Demo.ot --file plan.json --dry-run --json
overthink apply Demo.ot --file plan.json --json
overthink validate Demo.ot --json
overthink render Demo.ot --diagram API --output API.png
```

Вместо --file можно передать --stdin. Операции выполняются по порядку. Каждая промежуточная модель должна быть корректной. Ошибка содержит индекс операции с нуля. До успешной проверки пакета проект не меняется. При --dry-run новые UUID предварительные. Для повторного запуска используйте локальные ссылки ref. При --propose исходный документ остаётся прежним.

## Команды

После группы и действия передайте путь FILE либо --active. В операциях JSON заменяйте пробелы между частями команды точками, убирайте -- из имён параметров и пишите lineWidth и newName вместо line-width и new-name. Точный набор ключей каждой операции доступен в schema operations.

| Команда | Аргументы и результат |
|---|---|
| project create, inspect, update, open | --name для создания и переименования. inspect --full возвращает модель. open запускает GUI |
| diagram list, inspect, create, update, duplicate, delete | --diagram NAME, --name NEW. Для create нужен --type class, sequence или useCase. Копия сохраняет общие классы и получает новые локальные UUID |
| element list, inspect, references | --diagram для списка, --id для объекта и путей ссылок |
| element create, show, move, remove | --type class, abstract, interface, enumeration, actor, useCase или note. Для создания указать --name. Для show существующего объекта указать --id. move требует --x и --y, по умолчанию закрепляет объект. remove убирает представление |
| element update, delete | --id и --name, --package PATH, --owner UUID или --root. С --diagram меняйте свойства узла. Удаление из общей модели требует --cascade |
| member list, create, update, move, toggle, delete | --class UUID для списка и создания. При создании --type operation, attribute или literal и --name. Для остальных --id. move --index N считает от нуля. toggle меняет видимость в диаграмме |
| relation create, update, remove, delete | --from UUID --to UUID --type association и другие виды из схемы. --label задаёт подпись. update без --diagram меняет модель, с диаграммой меняет маршрут. remove убирает связь с диаграммы, delete удаляет везде |
| sequence participant create, update, delete | --type actor, participant, boundary, control, entity, database или queue и --name. Участник может ссылаться на общий класс |
| sequence message create, update | --type synchronous и другие виды, --from, --to, --label, необязательный --operation UUID. Для обновления --id и --text |
| sequence fragment create | Обернуть событие --id фрагментом --type alt, par, opt или loop с --condition |
| sequence branch create, update, delete | --id фрагмента, --condition. Для update и delete указать --branch N от нуля. Удалять можно пустую ветвь |
| sequence event update, move, delete | --id, место вставки через --before UUID, --after UUID или --fragment UUID --branch N. По умолчанию в конец |
| container create, update, delete, collapse, expand | --type package или system и --name при создании. Визуальный контейнер отличается от пакета модели |
| style list, inspect, create, update, delete | --name KEY, --fill, --stroke, --text, --line-width, --new-name |
| layout | --mode hybrid сохраняет ручные позиции, manual оставляет координаты, automatic перерассчитывает незакреплённые. --selection UUID,UUID ограничивает область. --packages требует полной automatic. --nesting qualified, inline или linked |
| validate | --diagram ограничивает проверку. --strict завершает команду ошибкой при предупреждении |
| render | --output NEW.png, NEW.pdf или NEW.svg. --transparent, --margin в пунктах, --scale для PNG от значения выше нуля до 16, по умолчанию 2 |
| export | --format puml, mermaid, svg, png или pdf и --output NEW. --selection UUID экспортирует объект. --all создаёт новый каталог. Проверяйте сообщения о потерях |

Для сложных свойств передавайте --fields с объектом v4. Например, `--fields '{"type":{"text":"Bool"},"isStatic":true}'` для метода, `--fields '{"routing":"orthogonal","points":[]}'` для маршрута или `--fields '{"overrides":{"fill":"#F1F1FF"}}'` для узла. При передаче parameters сохраните id существующих параметров. Для новых параметров без id ядро создаст UUID. Значение null снимает необязательное свойство. Вложенное значение заменяется целиком, поэтому сохраняйте нужные поля. Для подписей, UUID и служебных ссылок используйте специализированные операции. Все пути вывода должны быть свободны.

## Сессия, предложения и версии

```sh
overthink session list
overthink session inspect --active
overthink selection inspect --active
overthink diagram activate --active --diagram API
overthink selection set --active --id "$element"
overthink element reveal --active --id "$element"
overthink apply Demo.ot --file plan.json --propose
overthink proposal list Demo.ot
overthink proposal inspect Demo.ot --id "$proposal"
overthink proposal accept Demo.ot --id "$proposal"
overthink proposal reject Demo.ot --id "$proposal"
overthink history checkpoint Demo.ot --name "До правок"
overthink history list Demo.ot --diagram API
overthink history inspect Demo.ot --revision "$version"
overthink history export Demo.ot --revision "$version" --output Copy.ot
overthink diff Demo.ot --from "$version" --diagram API --output Changes.png
overthink history revert Demo.ot --revision "$version"
overthink history restore Demo.ot --revision "$version"
overthink history prune Demo.ot --keep 50
```

Это независимые примеры. Для открытого проекта CLI получает состояние из редактора. Принятие предложения в открытом проекте выполняется в GUI. Обычная запись создаёт соседнюю .history. Для создания или разовой автономной правки без истории используйте --no-history. Команды просмотра, проверки и экспорта обходятся без хранилища. Без истории недоступны прежние версии. history list возвращает размер в bytes и поддерживает --source cli, gui, agent, disk или restore. prune оставляет последние N версий, контрольные точки и снимки предложений. Для очистки закройте проект в GUI. diff поддерживает --from и --to, а также --against FILE. Для PNG укажите одну диаграмму. История и ограничения описаны в [архитектуре](architecture.md).

## Переход со старых команд

| Удалено | Используйте |
|---|---|
| inspect, open | project inspect, project open |
| add-diagram | diagram create |
| add | element create, container create или sequence participant create |
| connect | relation create или sequence message create |
| rename | update соответствующей сущности |
| scope | element update |
| fold | container collapse или expand |
| schema без аргументов | schema document |
| --kind | --type |

Список диаграмм теперь находится в result.diagrams. Ошибки возвращаются объектом. Для управления инструкциями остались skill path, skill install и skill uninstall.
