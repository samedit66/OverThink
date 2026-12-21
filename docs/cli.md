# CLI OverThink

`overthink mcp` без аргументов запускает сервер stdio. [Инструменты, аргументы и пример запроса](sessions.md#mcp-и-orca).

Поддерживается .ot v4. Версия протокола CLI и редактора — 2. Версия JSON-пакета операций — 1. Команды запускаются из PATH или из .build/release. Для пути с пробелами используйте кавычки. Выбор диаграммы через --diagram принимает UUID или точное имя. Если диаграмма одна, селектор можно опустить. Для неоднозначного имени нужен UUID.

[Как выполнять примеры](#как-выполнять-примеры) · [Проект и диаграммы](#проект-и-диаграммы) · [Элементы](#элементы) · [Поля и методы](#поля-и-методы) · [Связи](#связи) · [Последовательности](#последовательности) · [Контейнеры](#контейнеры) · [Стили](#стили) · [Компоновка и экспорт](#компоновка-и-экспорт) · [Работа с открытым редактором](#работа-с-открытым-редактором) · [Предложения агента](#предложения-агента) · [Справка и установка](#справка-и-установка)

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

Команда schema возвращает саму схему. Для проектных команд --json выдаёт компактный JSON в stdout. Успех обозначается ok=true. Проверяйте warnings даже при успехе. Ревизия — SHA-256 канонического документа. Текущую ревизию можно передать в --revision для одиночной правки или в baseRevision для пакета.

В ответах на изменения result описывает пути, вид правки и значения до и после. refs связывает временные имена с UUID. Без явного --ref создание обычно возвращает refs.created. applied=false означает предварительный просмотр либо предложение. Поле proposal содержит UUID предложения. Коды выхода 0, 1, 2 и 3 означают успех, ошибку операции, ошибку вызова и конфликт или недоступную сессию. При ошибке смотрите error.code, error.message и error.retryable. После тайм-аута проверьте фактическое состояние перед повтором.

## `apply` — пакет изменений

Проверяет и применяет несколько операций одной транзакцией. Для запуска нужны проект и один источник пакета — файл или стандартный ввод.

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

## Как выполнять примеры

Следующие разделы образуют отдельный сценарий. Начните в новом пустом каталоге с установленным CLI в PATH. Выполняйте команды по порядку в одной оболочке. Для извлечения UUID используется системная утилита plutil. Повторный запуск требует нового каталога. Не используйте рабочий проект для учебных удалений.

```sh
cd "$(mktemp -d)"
```

После имени команды укажите путь или `--active` для текущего сохранённого проекта. Даже по пути CLI может видеть несохранённые изменения открытого проекта. По умолчанию редактор получает предложения. В режиме прямой записи чистая сессия сохраняется сразу, при наличии локальных правок результат сохраняется вместе с ними автоматически или по ⌘S. Подробнее о [сессиях и предложениях](architecture.md).

Для операций модели доступны `--summary TEXT`, `--revision HASH`, предварительная проверка `--dry-run` или отправка `--propose`. При устаревшей ревизии CLI возвращает `revision_conflict`. Перечитайте проект и пересоберите пакет. Без открытой сессии обычная запись меняет файл сразу, а `--propose` возвращает `session_unavailable` без записи.

В JSON замените пробелы имени операции точками, опустите префикс -- у параметров, замените line-width и new-name на lineWidth и newName. Для сложных свойств передавайте --fields с объектом v4. Например, `--fields '{"type":{"text":"Bool"},"isStatic":true}'` для метода, `--fields '{"routing":"orthogonal","points":[]}'` для маршрута или `--fields '{"overrides":{"fill":"#F1F1FF"}}'` для узла. При передаче parameters сохраните id существующих параметров. Для новых параметров без id ядро создаст UUID. Значение null снимает необязательное свойство. Вложенное значение заменяется целиком, поэтому сохраняйте нужные поля. Для подписей, UUID и служебных ссылок используйте специализированные операции. Все пути вывода должны быть свободны.

## Проект и диаграммы

### `project create`

Создаёт новый проект по свободному пути. Укажите имя проекта. Можно проверить создание через `--dry-run`.

```sh
overthink project create Demo.ot --name Demo
```

### `project inspect`

Возвращает ревизию и обзор диаграмм. Флаг `--full` помещает в result всю модель.

```sh
overthink project inspect Demo.ot --full --json
```

### `project update`

Меняет название проекта внутри файла. Путь сохраняется.

```sh
overthink project update Demo.ot --name Services
```

### `diagram create`

Создаёт именованную диаграмму типа class, sequence, useCase или activity.

```sh
overthink diagram create Demo.ot --type class --name API
```

### `diagram list`

Выводит в result.diagrams имена, UUID, типы и состав диаграмм.

```sh
overthink diagram list Demo.ot
```

### `diagram inspect`

Возвращает полное представление листа с узлами и связями.

```sh
overthink diagram inspect Demo.ot --diagram API
```

### `diagram duplicate`

Копирует лист с новыми локальными UUID. Общие классы сохраняют идентичность.

```sh
overthink diagram duplicate Demo.ot --diagram API --name Copy
```

### `diagram update`

Переименовывает выбранную диаграмму.

```sh
overthink diagram update Demo.ot --diagram Copy --name Draft
```

### `diagram delete`

Удаляет лист вместе с локальными данными. Зависимости могут помешать удалению.

```sh
overthink diagram delete Demo.ot --diagram Draft
```

## Элементы

### `element create`

Создаёт элемент и размещает его. Типы для классов — class, abstract, interface, enumeration, для вариантов использования — actor и useCase. Для деятельности доступны initial, action, decision, merge, fork, join, timeEvent и final. Для заметки укажите note. Координаты передавайте парой.

```sh
overthink element create Demo.ot --diagram API --type class --name Client --json > result.json
client=$(plutil -extract refs.created raw result.json)
```

Создайте второй класс для связи.

```sh
overthink element create Demo.ot --diagram API --type class --name Server --json > result.json
server=$(plutil -extract refs.created raw result.json)
```

### `element list`

Показывает элементы листа с идентификаторами.

```sh
overthink element list Demo.ot --diagram API
```

### `element inspect`

Находит объект по UUID и возвращает его свойства.

```sh
overthink element inspect Demo.ot --id "$client"
```

### `element references`

Находит ссылки на объект. Проверьте их перед изменением общей модели.

```sh
overthink element references Demo.ot --id "$client"
```

### `element update`

Меняет объявление. Для заметки передайте новый текст через `--name TEXT` или `--fields '{"text":"Новый текст"}'`. Выберите один из этих способов. Для иерархии используйте `--package PATH`, `--owner UUID` или `--root`. Для оформления узла добавьте диаграмму и `--fields`.

```sh
overthink element update Demo.ot --id "$client" --name Consumer
```

### `element move`

Показывает перенос в точку (160, 100) в пунктах. Уберите `--dry-run` для записи. По умолчанию позиция закрепляется, отменить закрепление можно через `--pinned false`.

```sh
overthink element move Demo.ot --diagram API --id "$client" --x 160 --y 100 --dry-run
```

### `element remove`

Убирает представление с листа. Класс остаётся в модели.

```sh
overthink element remove Demo.ot --diagram API --id "$client"
```

### `element show`

Возвращает существующий объект на лист без создания копии.

```sh
overthink element show Demo.ot --diagram API --id "$client"
```

### `element delete`

Проверяет удаление из общей модели вместе с зависимостями. Требуется явный `--cascade`. Здесь и далее оставляйте предварительный просмотр там, где он указан.

```sh
overthink element delete Demo.ot --id "$client" --cascade --dry-run
```

## Поля и методы

### `member create`

Добавляет член класса. Выберите operation, attribute или literal. Вместо `--class` допустим `--owner`. Для параметров используйте `--fields`.

```sh
overthink member create Demo.ot --class "$server" --type operation --name start --json > result.json
method=$(plutil -extract refs.created raw result.json)
```

### `member list`

Показывает члены класса и их UUID.

```sh
overthink member list Demo.ot --class "$server"
```

### `member update`

Изменяет член по его собственному UUID. Можно указать видимость через `--visibility`.

```sh
overthink member update Demo.ot --id "$method" --name run
```

### `member move`

Ставит член на указанную позицию внутри класса. Индексы начинаются с нуля.

```sh
overthink member move Demo.ot --id "$method" --index 0
```

### `member toggle`

Переключает видимость члена только на выбранной диаграмме.

```sh
overthink member toggle Demo.ot --diagram API --id "$method"
```

### `member delete`

Проверяет удаление члена из класса. Проверьте связанные сообщения.

```sh
overthink member delete Demo.ot --id "$method" --dry-run
```

## Связи

### `relation create`

Соединяет два узла в заданном направлении. Виды связей приведены в [формате](document-format.md). Подпись необязательна.

```sh
overthink relation create Demo.ot --diagram API --from "$client" --to "$server" --type association --label API --json > result.json
edge=$(plutil -extract refs.created raw result.json)
```

### `relation update`

Меняет общую подпись. Для правки маршрута на одном листе укажите `--diagram` и `--fields`.

```sh
overthink relation update Demo.ot --id "$edge" --label Request
```

### `relation remove`

Проверяет скрытие связи на текущем листе.

```sh
overthink relation remove Demo.ot --diagram API --id "$edge" --dry-run
```

### `relation delete`

Проверяет удаление связи со всех листов. Укажите лист, где она видна.

```sh
overthink relation delete Demo.ot --diagram API --id "$edge" --dry-run
```

## Деятельность

Для потока управления используйте `controlFlow`. Флаг `--label` задаёт условие без скобок. Изменить его можно через `relation update` с полем `condition`.

```sh
overthink diagram create Demo.ot --type activity --name Checkout
overthink container create Demo.ot --diagram Checkout --type swimlane --name Store --x 0 --y 0
overthink element create Demo.ot --diagram Checkout --type decision --name Paid --x 100 --y 70 --json > result.json
paid=$(plutil -extract refs.created raw result.json)
overthink element create Demo.ot --diagram Checkout --type action --name Ship --x 60 --y 200 --json > result.json
ship=$(plutil -extract refs.created raw result.json)
overthink relation create Demo.ot --diagram Checkout --from "$paid" --to "$ship" --type controlFlow --label yes
```

## Последовательности

Подготовьте лист последовательности.

```sh
overthink diagram create Demo.ot --type sequence --name Flow
```

### `sequence participant create`

Добавляет участника. Доступны actor, participant, boundary, control, entity, database и queue.

```sh
overthink sequence participant create Demo.ot --diagram Flow --type actor --name User --json > result.json
userId=$(plutil -extract refs.created raw result.json)
```

Создайте получателя сообщения.

```sh
overthink sequence participant create Demo.ot --diagram Flow --type participant --name API --json > result.json
api=$(plutil -extract refs.created raw result.json)
```

### `sequence participant update`

Меняет имя участника. Для дополнительных свойств используйте `--fields`.

```sh
overthink sequence participant update Demo.ot --diagram Flow --id "$api" --name Backend
```

### `sequence participant delete`

Проверяет удаление участника до создания сообщений. Ссылки событий блокируют удаление.

```sh
overthink sequence participant delete Demo.ot --diagram Flow --id "$api" --dry-run
```

### `sequence message create`

Добавляет вызов. Для привязки к методу используйте `--operation UUID`. Типы сообщений и ограничения указаны в [формате](document-format.md). Место вставки задаётся как для перемещения события.

```sh
overthink sequence message create Demo.ot --diagram Flow --from "$userId" --to "$api" --type synchronous --label login --json > result.json
msg=$(plutil -extract refs.created raw result.json)
```

### `sequence message update`

Заменяет свободный текст сообщения. При создании используется label, при обновлении — text.

```sh
overthink sequence message update Demo.ot --diagram Flow --id "$msg" --text signIn
```

### `sequence event update`

Изменяет свойства события, здесь интервал в пунктах.

```sh
overthink sequence event update Demo.ot --diagram Flow --id "$msg" --fields '{"gap":24}'
```

### `sequence event move`

Переносит событие в конец. Для другого места задайте `--before UUID`, `--after UUID` или `--fragment UUID --branch N`.

```sh
overthink sequence event move Demo.ot --diagram Flow --id "$msg" --dry-run
```

### `sequence fragment create`

Оборачивает событие фрагментом alt, opt, loop или par. При alt и par может захватить следующее событие.

```sh
overthink sequence fragment create Demo.ot --diagram Flow --id "$msg" --type alt --condition valid --json > result.json
frag=$(plutil -extract refs.created raw result.json)
```

### `sequence branch create`

Добавляет пустую ветвь в alt или par.

```sh
overthink sequence branch create Demo.ot --diagram Flow --id "$frag" --condition retry
```

### `sequence branch update`

Меняет условие ветви по UUID фрагмента и индексу от нуля.

```sh
overthink sequence branch update Demo.ot --diagram Flow --id "$frag" --branch 0 --condition accepted
```

### `sequence branch delete`

Удаляет пустую третью ветвь. Проверьте порядок через diagram inspect.

```sh
overthink sequence branch delete Demo.ot --diagram Flow --id "$frag" --branch 2
```

### `sequence event delete`

Проверяет удаление события из последовательности.

```sh
overthink sequence event delete Demo.ot --diagram Flow --id "$msg" --dry-run
```

## Контейнеры

### `container create`

Создаёт рамку package для классов, system для вариантов использования или swimlane для деятельности. Рамка и пакет общей модели имеют разные UUID.

```sh
overthink container create Demo.ot --diagram API --type package --name Services --json > result.json
box=$(plutil -extract refs.created raw result.json)
```

### `container update`

Меняет свойства рамки. Размер задают `--width` и `--height`.

```sh
overthink container update Demo.ot --diagram API --id "$box" --name Backend
```

### `container collapse`

Сворачивает пакет по UUID рамки.

```sh
overthink container collapse Demo.ot --id "$box"
```

### `container expand`

Раскрывает пакет.

```sh
overthink container expand Demo.ot --id "$box"
```

### `container delete`

Проверяет удаление рамки. Сами классы сохраняются.

```sh
overthink container delete Demo.ot --diagram API --id "$box" --dry-run
```

## Стили

### `style create`

Создаёт именованный стиль. Цвета fill, stroke и text задаются в HEX, толщина line-width положительна.

```sh
overthink style create Demo.ot --name Accent --fill '#F1F1FF'
```

### `style list`

Показывает словарь стилей проекта.

```sh
overthink style list Demo.ot
```

### `style inspect`

Возвращает свойства стиля по ключу.

```sh
overthink style inspect Demo.ot --name Accent
```

### `style update`

Обновляет стиль и при переименовании исправляет ссылки на него.

```sh
overthink style update Demo.ot --name Accent --new-name Service --line-width 2
```

### `style delete`

Удаляет стиль с переносом оформления в локальные свойства.

```sh
overthink style delete Demo.ot --name Service
```

## Компоновка и экспорт

### `layout`

Размещает свободные элементы. По умолчанию hybrid сохраняет позиции, manual оставляет координаты, automatic перестраивает незакреплённые узлы. Ограничьте область через `--selection UUID,UUID`. Для `--packages` нужна полная automatic. Варианты `--nesting` — qualified, inline и linked.

```sh
overthink layout Demo.ot --diagram API --mode hybrid
```

### `validate`

Проверяет модель и диагностику листа. Без селектора проверяет все листы. Флаг `--strict` считает предупреждения ошибкой.

```sh
overthink validate Demo.ot --diagram API --json
```

### `render`

Создаёт PNG, PDF или SVG по расширению. Поля задаются в пунктах. Доступен `--transparent`. Масштаб PNG больше нуля и до 16 включительно, по умолчанию 2.

```sh
overthink render Demo.ot --diagram API --output API.png --scale 2 --margin 32
```

### `export`

Экспортирует в puml, mermaid, svg, png или pdf. Для объекта добавьте `--selection UUID`, для всех листов замените селектор на `--all` и задайте новый каталог. Проверьте предупреждения о потерях.

```sh
overthink export Demo.ot --diagram API --format mermaid --output API.mmd
```

### `diff`

Укажите один источник сравнения. С `--against FILE` команда сравнивает текущий проект с другим файлом. С `--proposal UUID` она сравнивает исходную и предложенную модели открытой сессии. Результат содержит список изменений всего проекта. Для изображения укажите диаграмму через `--diagram NAME|UUID` и новый PNG-файл через `--output PATH`.

```sh
cp Demo.ot Alternative.ot
overthink project update Alternative.ot --name Alternative
overthink diff Demo.ot --against Alternative.ot --json
```

## Работа с открытым редактором

### `project open`

Открывает учебный проект в установленном приложении. Дождитесь загрузки перед следующими командами.

```sh
overthink project open Demo.ot
```

### `session list`

Показывает доступную сессию либо пустой список. Стартовое окно и новый проект до первого сохранения в список не входят. При нескольких активных проектах CLI возвращает `session_unavailable`.

```sh
overthink session list
```

### `session inspect`

Возвращает путь, режим доступа, признак несохранённых правок `dirty`, активную диаграмму и выделение. Для доступной для редактирования модели ревизия учитывает и несохранённые изменения.

```sh
overthink session inspect --active
```

### Предложения агента

В панели «Предложения агента» выберите режим «Предложения» и закройте панель. Укажите путь или `--active`. Вне сессии команды предложений завершаются с кодом 3. Пример создаёт предложение переименовать проект и извлекает его UUID.

```sh
overthink project update Demo.ot --name Proposed --propose --json > result.json
proposal=$(plutil -extract proposal raw result.json)
```

### `proposal list`

Возвращает ожидающие предложения открытого проекта, начиная с последнего. Для каждого доступны UUID, время, описание, предупреждения и хеши двух состояний. Вне библиотеки список хранится в памяти до закрытия проекта. В библиотеке `--propose` работает и без открытого окна, а историю можно получить через `get_feedback`.

```sh
overthink proposal list Demo.ot --json
```

### `proposal inspect`

Показывает изменения между исходным и предложенным состояниями по `--id UUID`. Человек принимает или отклоняет весь пакет в панели «Предложения агента». После решения предложение исчезает из списка.

```sh
overthink proposal inspect Demo.ot --id "$proposal" --json
```

Чтобы увидеть изменения на диаграмме, выполните сравнение до принятия или отклонения предложения.

```sh
overthink diff Demo.ot --proposal "$proposal" --diagram API --output diff.png --json
```

В режиме «Только чтение» редактор также блокирует команды навигации и изменения выделения. Для следующих примеров оставьте режим «Предложения» и закройте панель.

### `diagram activate`

Переключает редактор на выбранный лист.

```sh
overthink diagram activate --active --diagram API
```

### `selection set`

Выделяет объект по UUID.

```sh
overthink selection set --active --id "$client"
```

### `selection inspect`

Показывает контекст с текущим выделением. Если на холсте выделена группа, массив `selection` содержит все её объекты с полями `id` и `name`.

```sh
overthink selection inspect --active
```

### `element reveal`

Показывает объект в редакторе.

```sh
overthink element reveal --active --id "$client"
```

## Справка и установка

### `--help`

Печатает общую справку для всех групп.

```sh
overthink --help
```

### `--version`

Выводит версию программы.

```sh
overthink --version
```

### `doctor`

Проверяет установку CLI, приложения и skill.

```sh
overthink doctor --json
```

### `schema capabilities`

Показывает версии протокола и документа, доступные операции и поддержку предложений в сессии.

```sh
overthink schema capabilities
```

### `schema document`

Выводит JSON Schema формата .ot.

```sh
overthink schema document
```

### `schema operations`

Выводит допустимые ключи пакета операций. Обязательные аргументы конкретных операций дополнительно проверяет ядро.

```sh
overthink schema operations
```

### `schema responses`

Показывает общие поля ответов и ошибок.

```sh
overthink schema responses
```

### `skill path`

Печатает путь к комплектным инструкциям.

```sh
overthink skill path
```

### `skill install`

Создаёт пользовательскую ссылку на skill текущей установки.

```sh
overthink skill install
```

### `skill uninstall`

Отключает ссылку текущей копии. Выполняйте только для отключения интеграции.

```sh
overthink skill uninstall
```
