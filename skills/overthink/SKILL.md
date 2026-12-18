---
name: overthink
description: Просмотр, редактирование, проверка и экспорт локальных UML-диаграмм OverThink v4 через CLI или открытый редактор macOS.
---

# Работа с диаграммами OverThink

Сначала выполни `overthink schema capabilities`. Эти инструкции рассчитаны на протокол 1 и документ v4. Используй CLI той же версии, что приложение и skill. Проверь установку через `overthink doctor --json`. В репозитории используй свежую сборку из .build/release или .build/debug.

1. Для известного пути выполни `overthink project inspect FILE --json`, для выделения — `overthink selection inspect --active --json`. Проверь путь, блокировку, диаграмму и ревизию. Вместо FILE можно указать --active для сохранённого проекта. Даже запрос по пути может вернуть несохранённые изменения открытой сессии. При неоднозначности используй UUID. Перед изменением общих объявлений проверь `element references`.
2. Создавай проект через `overthink project create NEW.ot --name NAME`. В репозитории смотри docs/cli.md. При отдельной установке используй `overthink --help`, `overthink schema operations` и `overthink schema document`. Сохраняй UUID, ручные позиции, закрепления, маршруты и несвязанные данные. Не перезаписывай JSON проекта напрямую, не подменяй блокировки и не редактируй .history.
3. Для существующего проекта объедини задачу в одну транзакцию. Подставь revision из inspect вместо HASH. Пример файла PLAN.json для создания листа и класса приведён ниже. Используй ref для временных ссылок.
4. Выполни `overthink apply FILE --file PLAN.json --dry-run --json`. Проверь предупреждения, удаления и затронутые диаграммы. Вместо --file можно использовать --stdin. Применяй каскадное удаление и полную автоматическую компоновку только при необходимости.
5. Отправь пакет один раз через `overthink apply FILE --file PLAN.json --json`. Для рассмотрения человеком добавь --propose. Проверь applied, proposal, revision и warnings. В редакторе по умолчанию включены предложения. Не одобряй собственные предложения и не обходи ограничения сессии. При конфликте перечитай проект и согласуй изменения с текущим состоянием. После тайм-аута проверь историю и список предложений до повтора.
6. Выполни `overthink validate FILE --json`. Для сохранённой правки вызови `overthink render FILE --diagram ID --output NEW.png --json` и осмотри изображение. Для предложения используй `proposal inspect` и `diff FILE --from BASE --to CANDIDATE --diagram ID --output NEW.png` с хешами из `proposal list`. Сообщи предупреждения, потери и ревизию или UUID ожидающего предложения. Запускай GUI только по запросу.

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
