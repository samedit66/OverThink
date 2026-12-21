---
name: overthink
description: Просмотр, редактирование, проверка и экспорт локальных UML-диаграмм OverThink v4 через CLI или открытый редактор macOS.
---

# Работа с диаграммами OverThink

Для библиотеки используй MCP `overthink mcp`: уточни `sessionId` через `list_sessions` по абсолютному worktree, не выбирай первый из нескольких. Прочитай `get_session`, `list_diagrams`, проверь ревизию и права. Передай проверенные операции в `propose_changes`, вопросы без правок — в `ask_questions`. Операции варианта показывают альтернативу, а не изменяют предложение. Проверь `get_feedback` до повтора. Не принимай решения за человека. В библиотеке предложения сохраняются после закрытия окна, `--propose` работает и без окна. Ниже описан режим отдельных файлов.

Сначала выполни `overthink schema capabilities`. Проверь совместимость (OverThink protocol 2, document v4). Версия пакета операций остаётся 1. Используй CLI той же версии, что приложение и skill. Проверь установку через `overthink doctor --json`. В репозитории используй свежую сборку из .build/release или .build/debug.

Для диаграммы деятельности создай `diagram.create` с типом `activity`. Узлы `element.create` имеют типы `initial`, `action`, `decision`, `merge`, `fork`, `join`, `timeEvent`, `final`. Задай каждому имя и отдельный ref. Для дорожек используй `container.create` с типом `swimlane`. Соединяй узлы через `relation.create` с типом `controlFlow`, условие ветви передавай в `label` без скобок.

1. Для известного пути выполни `overthink project inspect FILE --json`, для выделения — `overthink selection inspect --active --json`. Проверь путь, блокировку, диаграмму и ревизию. Вместо FILE можно указать --active для сохранённого проекта. Даже запрос по пути может вернуть несохранённые изменения открытой сессии. При неоднозначности используй UUID. Перед изменением общих объявлений проверь `element references`.
2. Создавай проект через `overthink project create NEW.ot --name NAME`. В репозитории смотри docs/cli.md. При отдельной установке используй `overthink --help`, `overthink schema operations` и `overthink schema document`. Сохраняй UUID, ручные позиции, закрепления, маршруты и несвязанные данные. Не перезаписывай JSON проекта напрямую и не подменяй блокировки.
3. Для существующего проекта объедини задачу в одну транзакцию. Подставь revision из inspect вместо HASH. Пример файла PLAN.json для создания листа и класса приведён ниже. Используй ref для временных ссылок.
4. Выполни `overthink apply FILE --file PLAN.json --dry-run --json`. Проверь предупреждения, удаления и затронутые диаграммы. Вместо --file можно использовать --stdin. Применяй каскадное удаление и полную автоматическую компоновку только при необходимости.
5. Отправь пакет один раз через `overthink apply FILE --file PLAN.json --json`. Для рассмотрения человеком добавь --propose. Это требует открытой сессии. При session_unavailable не повторяй запрос без флага. Вне сессии обычный apply сразу записывает файл. Проверь applied, proposal, revision и warnings. В редакторе по умолчанию включены предложения. Решение принимает человек в GUI. Предложения удаляются при закрытии проекта. Учитывай это и не обходи ограничения сессии. При конфликте перечитай проект и согласуй изменения с текущим состоянием. После тайм-аута проверь текущую ревизию и список предложений открытой сессии до повтора.
6. Выполни `overthink validate FILE --json`. Для сохранённой правки вызови `overthink render FILE --diagram ID --output NEW.png --json` и осмотри изображение. Для предложения используй `proposal inspect FILE --id UUID` и `diff FILE --proposal UUID --diagram ID --output NEW.png` с UUID из `proposal list FILE`. Сообщи предупреждения, потери и ревизию или UUID ожидающего предложения. Запускай GUI только по запросу.

```json
{
  "version": 1,
  "baseRevision": "HASH",
  "summary": "Добавить лист API и класс Client",
  "operations": [
    {"op":"diagram.create","type":"class","name":"API","ref":"sheet"},
    {"op":"element.create","diagram":{"ref":"sheet"},"type":"class","name":"Client"}
  ]
}
```
