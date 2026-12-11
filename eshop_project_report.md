# Итоговый отчёт проекта eshop

**Группа:** ПИ 4-2  
**Студент:** Епифанова Татьяна  

## 1. Описание БД

**База данных:** eshop. **СУБД:** PostgreSQL 17.11, Windows 10. Учебная база интернет-магазина хранит клиентов, товары, заказы, позиции, категории и промокоды. Служебные таблицы предусмотрены для аудита, истории цен и истории миграций. Общие суммы заказов доступны через представление `orders_summary`.

В лабораторной №1 установка и первоначальная проверка выполнялись на Chinook; работа с eshop началась в лабораторной №2. В №6 малый учебный набор увеличен оригинальным скриптом преподавателя. Ниже приведено текущее состояние после №10; отчёты №1–9 сохраняют исторические схемы и измерения своих этапов.

Отчёты и SQL в reports/ относятся к соответствующим этапам курса. Их нельзя последовательно запускать поверх конечной схемы 008. Актуальный набор миграций находится в корневом migrations/.

### ERD

Диаграмма обновлена по фактическому каталогу: восемь бизнес-таблиц, отдельно служебная история и представление. Исходная [схема лабораторной №2](reports/lab02/eshop_erd.png) использована для сопоставления. Актуальный редактируемый источник — [eshop_final_erd.mermaid](reports/lab10/eshop_final_erd.mermaid); его текст включён ниже согласно шаблону. Отсутствие связи на схеме означает отсутствие соответствующего FK в базе: `manager_id` пока хранит служебный ноль, а `price_history.product_id` не объявлен внешним ключом.

```mermaid
erDiagram
    customers ||--o{ orders : "customer_id"
    orders ||--o{ order_items : "order_id, DELETE CASCADE"
    products ||--o{ order_items : "product_id"
    categories |o--o{ products : "category_id, NULL допустим"
    promo_codes |o--o{ orders : "promo_code_id, NULL допустим"

    customers {
        bigint id PK
        text full_name "NOT NULL"
        text email UK "NOT NULL"
        text phone "NULL; текущие значения замаскированы"
        text region "NOT NULL"
        timestamptz created_at "NULL, DEFAULT now()"
        bytea phone_encrypted "NULL допустим; заполнено 20000"
        integer loyalty_points "NULL допустим, DEFAULT 0"
    }
    products {
        bigint id PK
        text name "NOT NULL"
        text description "NULL"
        numeric price "NUMERIC(10,2), NOT NULL, CHECK > 0"
        integer stock_qty "NOT NULL, DEFAULT 0, CHECK >= 0"
        timestamptz created_at "NULL, DEFAULT now()"
        integer category_id FK "NULL допустим"
    }
    orders {
        bigint id PK
        bigint customer_id FK "NOT NULL"
        text status "NOT NULL, DEFAULT pending, CHECK"
        numeric total_amount "NUMERIC(12,2), NOT NULL, DEFAULT 0"
        timestamptz created_at "NULL, DEFAULT now()"
        integer promo_code_id FK "NULL допустим"
        integer manager_id "NOT NULL; 0 = не назначен; НЕ FK"
        timestamptz confirmed_at "NOT NULL, без DEFAULT"
    }
    order_items {
        bigint id PK
        bigint order_id FK "NOT NULL"
        bigint product_id FK "NOT NULL"
        integer quantity "NOT NULL, CHECK > 0"
        numeric unit_price "NUMERIC(10,2), NOT NULL, CHECK > 0"
    }
    categories {
        integer id PK
        text name UK "NOT NULL"
    }
    promo_codes {
        integer id PK
        text code UK "NOT NULL"
        numeric discount_pct "NUMERIC(5,2), NOT NULL, CHECK 1..99"
        date valid_until "NULL"
        boolean is_active "NOT NULL, DEFAULT true"
    }
    audit_log {
        bigint id PK
        text action "NULL"
        timestamptz created_at "NULL, DEFAULT now()"
    }
    price_history {
        bigint id PK
        bigint product_id "NULL; внешнего ключа нет"
        numeric old_price "NUMERIC(10,2), NULL"
        timestamptz changed_at "NULL, DEFAULT now()"
    }
    %% Служебная таблица; не имеет внешних ключей к предметной модели.
    flyway_schema_history {
        integer installed_rank PK
        varchar(50) version "NULL"
        varchar(200) description "NOT NULL"
        varchar(20) type "NOT NULL"
        varchar(1000) script "NOT NULL"
        integer checksum "NULL"
        varchar(100) installed_by "NOT NULL"
        timestamp installed_on "NOT NULL, DEFAULT now()"
        integer execution_time "NOT NULL"
        boolean success "NOT NULL"
    }
    %% Представление, не таблица; security_invoker=true, связей FK нет.
    orders_summary {
        text customer_name "из customers.full_name"
        text region "из customers.region"
        text status "из orders.status"
        bigint order_count "COUNT"
        numeric total_revenue "SUM orders.total_amount"
    }
```

### Таблицы и представление

| Таблица | Строк | Назначение |
|---|---:|---|
| customers | 20 000 | Клиенты; full_name, регион, замаскированный телефон и его шифротекст, баллы лояльности |
| products | 1 000 | Товары, цена, остаток, необязательная категория |
| orders | 200 000 | Заказы, клиент, статус, сумма, промокод, manager_id и confirmed_at |
| order_items | 600 000 | Позиции заказов, товар, количество и цена |
| audit_log | 0 | Предусмотренная исходной схемой таблица; не журнал pgAudit |
| price_history | 0 | Предусмотренная таблица истории цен |
| categories | 3 | Категории товаров |
| promo_codes | 2 | Учебные промокоды |
| flyway_schema_history | 10 | Служебная история Flyway |

Всего 821 015 строк, включая историю. В public **23 валидных/готовых индекса**, **23 проверенных ограничения pg_constraint**, **6 политик RLS**; NOT NULL проверяется отдельно по свойствам столбцов PostgreSQL 17. `orders_summary` содержит 44 464 группы, сумма order_count — 200 000, total_revenue — 999 393 484,68. Обновление имён не изменило результат представления, что подтверждено EXCEPT ALL в обе стороны.

Состояния заказов сохранены после лабораторной №7: delivered 170 033, cancelled 10 098, shipped 10 036, processing 5 911, pending 3 922. Категории: «Электроника» — 479 товаров, «Периферия» — 413, «Аксессуары» — 108. Даты действия промокодов сохранены как учебные данные.

Подтверждения: [итоговый DBeaver](reports/lab10/screenshots/08_final_eshop_state.png), [схема pg_dump](reports/lab10/eshop_final_schema.sql), [проверочные запросы](reports/lab10/sql/03_final_checks.sql). 

## 2. Ролевая модель

### Матрица эффективных привилегий

Матрица получена через has_database_privilege, has_schema_privilege и has_table_privilege, с учётом наследования. **T9** — все девять таблиц public: customers, products, orders, order_items, audit_log, price_history, categories, promo_codes, flyway_schema_history. **B8** — те же таблицы без служебной истории. Прочерк означает отсутствие соответствующей табличной привилегии. Видимость строк через RLS рассматривается отдельно ниже.

| Роль | CONNECT eshop | USAGE public | SELECT таблиц | INSERT таблиц | UPDATE таблиц | DELETE |
|---|---|---|---|---|---|---|
| postgres | да | да | T9 | T9 | T9 | T9 |
| eshop_readonly | да | да | T9 | — | — | — |
| analyst_ivanova | да | да | T9 | — | — | — |
| eshop_report | да | да | T9 | — | — | — |
| analyst_petrov | да | да | T9 | — | — | — |
| eshop_app | да | да | customers, products, orders, order_items | orders, order_items | orders, order_items | — |
| app_backend | да | да | customers, products, orders, order_items | orders, order_items | orders, order_items | — |
| eshop_manager | да | да | T9 | B8 | B8 | — |
| manager_smirnov | да | да | T9 | B8 | B8 | — |
| eshop_auditor | да | да | customers, orders | — | — | — |

CONNECT у NOLOGIN-профиля — право доступа к базе, а не разрешение самостоятельного входа. Приложение наследует USAGE шести исходных последовательностей, но не новых categories_id_seq/promo_codes_id_seq. Управляющий профиль имеет USAGE всех восьми. Права на последовательность не заменяют INSERT на таблицу. Проверочные запросы сохранены в [03_final_checks.sql](reports/lab10/sql/03_final_checks.sql), блок submission_access_matrix.

Роли из [лабораторной №2](reports/lab02/lab_02_Епифанова.md) сохранены. Профиль NOLOGIN объединяет права, а пользователь LOGIN получает их через членство.

| Роль | Тип | Фактическое назначение |
|---|---|---|
| postgres | LOGIN, superuser | Администрирование и миграции; прямое подключение 5432 |
| eshop_readonly | NOLOGIN | SELECT на таблицы public и orders_summary через существующие grants/default privileges |
| eshop_report | NOLOGIN | SELECT на таблицы и представление; политика регионального чтения customers ему не назначена |
| eshop_manager | NOLOGIN | SELECT/INSERT/UPDATE предметных таблиц, без DELETE; у истории Flyway только SELECT; также выдан ACL представления |
| eshop_app | NOLOGIN | SELECT customers/products, SELECT/INSERT/UPDATE orders/order_items |
| analyst_ivanova | LOGIN | Член eshop_readonly; чтение с ограничениями RLS |
| analyst_petrov | LOGIN | Член eshop_report; несмотря на GRANT SELECT, RLS не разрешает строки customers/orders |
| app_backend | LOGIN | Член eshop_app, прикладное подключение напрямую или через PgBouncer |
| manager_smirnov | LOGIN | Член eshop_manager; существующий локальный пользователь, не обязательная роль установочных скриптов №2 |
| eshop_auditor | NOLOGIN | Объектный аудит SELECT customers/orders; административных прав нет |
| repl_user | LOGIN, REPLICATION | Учебная физическая резервная копия; не прикладной пользователь |

ACL агрегатного представления не делает его автоматически изменяемым. У eshop_app нет SELECT на categories, promo_codes, orders_summary и историю Flyway. Существующие DEFAULT PRIVILEGES при создании истории выдали eshop_manager SELECT/INSERT/UPDATE. Лишние права изменения истории отозваны точечно; manager_smirnov потерял их и через наследование. У postgres сохранены все необходимые права, у управляющего профиля и аналитиков — SELECT, у приложения и PUBLIC прав на историю нет. Данные истории не изменялись. Членство, права предметных таблиц и DEFAULT PRIVILEGES сохранены: при будущем создании служебных таблиц ACL необходимо проверять отдельно. Подробная матрица эффективных прав — в [основном отчёте](reports/lab10/lab_10_Епифанова.md#44-защита-истории-flyway).

**RLS:** customers_by_region назначена только eshop_readonly и сравнивает region с `app.current_region`. eshop_report не является членом eshop_readonly и не наследует эту политику. Manager имеет отдельную разрешающую политику. На orders SELECT для eshop_app ограничен pending/processing; выражения его INSERT WITH CHECK и UPDATE USING/WITH CHECK — true. Названия политик записи сами по себе не ограничивают статусы. Всего шесть политик, они не изменялись. Владение таблицами и суперпользователь обходят обычную RLS; проверки пользователей выполнялись с учётом этого.

SQL действующей региональной политики получен из pg_policies; это определение уже существующей политики, повторно создавать её не нужно:

```sql
CREATE POLICY customers_by_region ON public.customers
FOR SELECT TO eshop_readonly
USING ((region = current_setting('app.current_region'::text, true)));
```

Пример проверки под postgres с временным переходом в роль аналитика:

```sql
BEGIN READ ONLY;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region = 'MSK';
SELECT count(*) FROM customers;
ROLLBACK;
```

Обычный GRANT разрешает операцию над таблицей, RLS ограничивает строки. При включённой RLS без применимой разрешающей политики действует **default-deny**: обычный пользователь получает 0 строк. Поэтому одинаковый GRANT SELECT у аналитиков не означает одинаковую видимость. Это сочетание RBAC (профили ролей) и проверки атрибута региона средствами RLS; значение региона должно устанавливаться доверенным приложением, само по себе произвольное SET не является проверкой личности.

Проверены оба аналитика в чистом соединении через SET LOCAL ROLE; каждый опыт с регионом завершён ROLLBACK. session_user = postgres, current_user — указанный аналитик: это проверка полномочий роли, не отдельная аутентификация.

| Аналитик | Контекст | customers | orders | orders_summary |
|---|---|---:|---:|---:|
| analyst_ivanova | MSK | 1 007 | 0 | 0 |
| analyst_ivanova | SPB | 4 807 | 0 | 0 |
| analyst_ivanova | Не установлен | 0 | 0 | 0 |
| analyst_petrov | MSK | 0 | 0 | 0 |
| analyst_petrov | SPB | 0 | 0 | 0 |
| analyst_petrov | Не установлен | 0 | 0 | 0 |

У Ивановой видимые телефоны замаскированы и зашифрованы. Петров имеет обычный SELECT, но разрешающей политики customers нет, поэтому действует запрет по умолчанию. На orders ни у одного аналитика нет разрешающей SELECT-политики. Представление с `security_invoker = true` применяет их права и RLS: оба получают 0 строк, тогда как postgres — 44 464 группы. `app_backend` при отдельных TLS-подключениях напрямую и через пул видит одинаково **9 833** заказа. PID, число строк и pg_stat_ssl проверены в одной транзакции на каждом подключении; клиентский TLS дополнительно подтверждён psql `\conninfo`. RLS ради совпадения с общим количеством не отключалась.

## 3. Резервное копирование

Действует [регламент лабораторной №3](reports/lab03/backup_policy.md). Примерные значения шаблона заменены ранее согласованной политикой:

| Тип | Частота / время, Москва | Хранение |
|---|---|---|
| Custom pg_dump -Fc | Ежедневно, 02:00 | 14 дней |
| Globals | Воскресенье, 02:30 | 4 недели |
| Физическая pg_basebackup | Воскресенье, 03:00 | 4 недели |
| Архив WAL | Непрерывно | Не менее 7 дней и пока сегменты нужны всем сохраняемым физическим копиям |

Это регламент, а не заявление о настроенном планировщике: скрипт автоматизации реально запускался вручную; задача Windows по расписанию не установлена. Базовая физическая копия находится в `C:\backup\eshop\lab03_20261202\basebackup`, WAL — в `C:\DBA_private\lab3\wal_archive`. Проверка pg_verifybackup подтверждена в принятой лабораторной №3; повторная проверка также успешна: `backup successfully verified`, код завершения 0. Физическое восстановление не повторялось.

| Параметр | Учебная цель | Ограничение |
|---|---|---|
| RPO | Не более 24 часов для ежедневного логического копирования | Зависит от успешности и доступности копий |
| RTO | 2 часа | Цель, а не гарантированное время аварийного восстановления |

`archive_timeout = 60s` не гарантирует RPO 60 секунд: нужны непрерывная цепочка WAL, исправный архив и подходящая физическая копия. Настоящий PITR требует воспроизведения WAL; он не заменяется импортом последнего pg_dump.

В [лабораторной №4](reports/lab04/lab_04_Епифанова.md) реально проверены выборочное восстановление order_items (**0,160 с**) и полное восстановление малого набора в другую базу (**0,218 с**). У pg_restore -t продемонстрированы отсутствующие зависимости PK/FK/индексов/последовательности. Учебная катастрофа и логическое восстановление (**0,294 с**) были **симуляцией PITR**, не replay WAL. Эти измерения малого набора нельзя переносить на текущие 821 005 бизнес-строк или считать полным производственным RTO.

Перед №10 создан и восстановлен custom-дамп **12 385 281 байт**; путь и SHA-256 приведены в [основном отчёте](reports/lab10/lab_10_Епифанова.md#страховка). После проверок временная база удалена. Копии на диске C: не обеспечивают защиту от отказа этого диска и не выполняют правило 3-2-1.

### Порядок действий при аварии

1. Определить масштаб повреждения: отдельная таблица, ошибочный DML, потеря базы или отказ узла; зафиксировать время и доступные журналы.
2. Ограничить новые изменения и согласовать учебное окно восстановления; сохранить доступные доказательства. Исходные копии не перезаписывать.
3. Выбрать проверенную копию. Для логического восстановления — подходящий pg_dump; для PITR — совместимую физическую копию и непрерывную цепочку WAL до нужной точки.
4. Восстановить в изолированной среде. Логический архив: pg_restore, Plain: psql. Для настоящего PITR: отдельный совместимый кластер, restore_command, recovery.signal и recovery_target_time; сначала проверить цель, затем запускать recovery. Это план, не выполненный replay WAL.
5. Проверить количества и содержимое строк, PK/FK, индексы, последовательности, роли/RLS, представления и прикладные smoke-тесты; учесть зависимости выборочного pg_restore -t.
6. Оценить потерянные операции между целевой точкой и аварией, согласовать их повторное проведение и фактические RPO/RTO.
7. Вернуть систему в работу только после проверок, наблюдать за ошибками и зафиксировать причины инцидента. Роли, каналы связи и эскалация описаны в [Failover Runbook](reports/lab04/failover_runbook.md); реальные контакты и уведомления в учебном опыте не выдумывались.

## 4. Мониторинг и пороги

### Показатели при итоговой проверке

Диагностика выполнена без изменения данных и сброса статистики. Значения n_live_tup/n_dead_tup — оценки PostgreSQL, а не замена точного COUNT. Формула соответствует методике курса: `100.0 * n_dead_tup / NULLIF(n_live_tup + n_dead_tup, 0)`.

| Таблица | n_live_tup | n_dead_tup | dead_pct |
|---|---:|---:|---:|
| audit_log | 0 | 0 | NULL — пустая таблица |
| categories | 3 | 0 | 0,00% |
| customers | 20 000 | 0 | 0,00% |
| flyway_schema_history | 10 | 0 | 0,00% |
| order_items | 600 000 | 0 | 0,00% |
| orders | 200 000 | 0 | 0,00% |
| price_history | 0 | 0 | NULL — пустая таблица |
| products | 1 000 | 0 | 0,00% |
| promo_codes | 2 | 0 | 0,00% |

Cache hit ratio — **99,52%**, blks_hit **46 757 941**, blks_read **227 432**. Соединений eshop — **7**: 1 active (проверочный запрос), 6 idle. Других транзакций длительнее 5 минут, idle in transaction и ожиданий Lock — **0 / 0 / 0**. Это текущий срез; ниже отдельно сохранены исторические измерения №5 и срез после обслуживания №10. Запросы — блок submission_monitoring в [03_final_checks.sql](reports/lab10/sql/03_final_checks.sql).

Используются pg_stat_activity, pg_locks/pg_blocking_pids, pg_stat_user_tables, pg_stat_user_indexes, pg_stat_database, pg_stat_archiver, pg_stat_ssl, pg_stat_statements и журналы PostgreSQL. [Лабораторная №5](reports/lab05/lab_05_Епифанова.md) показала: pg_cancel_backend у idle in transaction не освобождает удерживаемую блокировку; корректное завершение транзакции освобождает её. Медленный запрос и ожидание блокировки найдены в реальных журналах.

| Метрика | Историческое измерение №5 | Итоговый срез №10 |
|---|---|---|
| Cache hit ratio базы | 99,65%, малый набор | 99,54%, накопительная статистика |
| Dead tuples | 60 версий products перед очисткой | После обслуживания n_dead_tup = 0 у всех таблиц |
| Соединения с eshop | Эксперимент с независимыми блокирующими сессиями | При проверке 7: 1 active (проверочный запрос), 6 idle |
| idle in transaction / ожидание Lock | Создавались и затем устранены | 0 / 0 |

Cache hit ratio — отношение попаданий к hit + read, не вероятность отсутствия дискового I/O на уровне ОС. Статистика накопительная и зависит от прогрева и окна наблюдения; 99,54% не является прямым сравнением производительности с малым набором. Dead_pct для пустых таблиц не вычисляется из-за нулевого знаменателя. Большая доля мёртвых версий у крошечной таблицы сама по себе не означает аварию.

Следующие пороги — **предлагаемые правила наблюдения**, автоматические оповещения в работе не развёрнуты:

| Метрика | Предупреждение | Критический уровень / действие |
|---|---|---|
| Подключения / max_connections | >80% устойчиво | >95%; проверить очередь и лимиты |
| Cache hit ratio после прогрева | <95% | <90% устойчиво; проверить планы и память |
| Мёртвые строки на таблицу | >10 000 | >50 000; учитывать долю, размер, скорость изменений и порог autovacuum |
| dead_pct | >10% устойчиво при заметном объёме изменений | >20% и >50 000 мёртвых версий; учитывать размер таблицы и работоспособность autovacuum |
| idle in transaction | >60 с | >5 мин; выяснить владельца и влияние блокировок |
| Ожидание блокировки | >2 с | >10 с; найти блокирующую транзакцию |
| Медленные запросы | Логируются от 500 мс | Повторяющееся превышение требует анализа, не автоматического убийства |
| Архивирование WAL | Рост failed_count или отставание от ожидаемой активности | Проверить команду, место и непрерывность цепочки |
| Replication lag | Не применимо | Потоковая реплика не развёрнута; числа 1/10 с из шаблона не выдаются за действующие алерты |

## 5. Производительность


### Реальные планы сопоставимого эксперимента №6

Запрос выполнен на 200 000 заказов до и после четырёх индексов, по три запуска в одной транзакции с фиксированным now(). Взяты третьи запуски: **195,840 → 17,471 мс**, ускорение **11,21 раза**, по **411** строк результата. Это исторические измерения, они не перезапускались после изменения схемы. Ниже полные планы, дословно перенесённые из [lab06_report.md](reports/lab06/lab06_report.md).

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.id, o.status, c.email, c.region,
       SUM(oi.unit_price * oi.quantity) AS total
FROM   orders o
JOIN   customers c ON c.id = o.customer_id
JOIN   order_items oi ON oi.order_id = o.id
WHERE  c.region = 'MSK'
  AND  o.created_at > now() - interval '30 days'
GROUP  BY o.id, o.status, c.email, c.region
ORDER  BY total DESC;
```

<details>
<summary>До индексов — полный EXPLAIN (ANALYZE, BUFFERS)</summary>

```text
Sort  (cost=13812.58..13815.65 rows=1227 width=71) (actual time=188.495..195.702 rows=411 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=7553
  ->  Finalize GroupAggregate  (cost=13592.05..13749.63 rows=1227 width=71) (actual time=186.224..195.349 rows=411 loops=1)
        Group Key: o.id, c.email
        Buffers: shared hit=7553
        ->  Gather Merge  (cost=13592.05..13724.07 rows=1022 width=71) (actual time=186.201..194.495 rows=800 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=7553
              ->  Partial GroupAggregate  (cost=12592.03..12606.08 rows=511 width=71) (actual time=111.849..112.391 rows=267 loops=3)
                    Group Key: o.id, c.email
                    Buffers: shared hit=7553
                    ->  Sort  (cost=12592.03..12593.31 rows=511 width=49) (actual time=111.833..111.873 rows=411 loops=3)
                          Sort Key: o.id, c.email
                          Sort Method: quicksort  Memory: 66kB
                          Buffers: shared hit=7553
                          Worker 0:  Sort Method: quicksort  Memory: 31kB
                          Worker 1:  Sort Method: quicksort  Memory: 63kB
                          ->  Hash Join  (cost=4386.12..12569.04 rows=511 width=49) (actual time=35.063..111.341 rows=411 loops=3)
                                Hash Cond: (o.customer_id = c.id)
                                Buffers: shared hit=7463
                                ->  Parallel Hash Join  (cost=3906.54..12062.80 rows=10151 width=35) (actual time=29.612..103.584 rows=8110 loops=3)
                                      Hash Cond: (oi.order_id = o.id)
                                      Buffers: shared hit=6788
                                      ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=18) (actual time=0.015..22.220 rows=200000 loops=3)
                                            Buffers: shared hit=5000
                                      ->  Parallel Hash  (cost=3846.82..3846.82 rows=4777 width=25) (actual time=29.400..29.401 rows=2703 loops=3)
                                            Buckets: 8192  Batches: 1  Memory Usage: 576kB
                                            Buffers: shared hit=1788
                                            ->  Parallel Seq Scan on orders o  (cost=0.00..3846.82 rows=4777 width=25) (actual time=0.022..41.782 rows=4055 loops=2)
                                                  Filter: (created_at > (now() - '30 days'::interval))
                                                  Rows Removed by Filter: 95945
                                                  Buffers: shared hit=1788
                                ->  Hash  (cost=467.00..467.00 rows=1007 width=30) (actual time=5.110..5.110 rows=1007 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 71kB
                                      Buffers: shared hit=651
                                      ->  Seq Scan on customers c  (cost=0.00..467.00 rows=1007 width=30) (actual time=0.739..4.810 rows=1007 loops=3)
                                            Filter: (region = 'MSK'::text)
                                            Rows Removed by Filter: 18993
                                            Buffers: shared hit=651
Planning:
  Buffers: shared hit=19
Planning Time: 0.504 ms
Execution Time: 195.840 ms
```

</details>

<details>
<summary>После индексов — полный EXPLAIN (ANALYZE, BUFFERS)</summary>

```text
Sort  (cost=3900.45..3903.52 rows=1227 width=71) (actual time=17.132..17.181 rows=411 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=4477
  ->  HashAggregate  (cost=3822.16..3837.50 rows=1227 width=71) (actual time=16.383..16.762 rows=411 loops=1)
        Group Key: o.id, c.email
        Batches: 1  Memory Usage: 321kB
        Buffers: shared hit=4477
        ->  Nested Loop  (cost=410.05..3806.82 rows=1227 width=49) (actual time=2.436..14.264 rows=1233 loops=1)
              Buffers: shared hit=4477
              ->  Hash Join  (cost=409.63..2361.06 rows=409 width=39) (actual time=2.424..9.888 rows=411 loops=1)
                    Hash Cond: (o.customer_id = c.id)
                    Buffers: shared hit=2011
                    ->  Bitmap Heap Scan on orders o  (cost=155.36..2085.48 rows=8121 width=25) (actual time=1.128..6.200 rows=8110 loops=1)
                          Recheck Cond: (created_at > (now() - '30 days'::interval))
                          Heap Blocks: exact=1768
                          Buffers: shared hit=1793
                          ->  Bitmap Index Scan on idx_orders_created_at  (cost=0.00..153.33 rows=8121 width=0) (actual time=0.648..0.649 rows=8110 loops=1)
                                Index Cond: (created_at > (now() - '30 days'::interval))
                                Buffers: shared hit=25
                    ->  Hash  (cost=241.68..241.68 rows=1007 width=30) (actual time=1.279..1.280 rows=1007 loops=1)
                          Buckets: 1024  Batches: 1  Memory Usage: 71kB
                          Buffers: shared hit=218
                          ->  Bitmap Heap Scan on customers c  (cost=12.09..241.68 rows=1007 width=30) (actual time=0.124..0.900 rows=1007 loops=1)
                                Recheck Cond: (region = 'MSK'::text)
                                Heap Blocks: exact=216
                                Buffers: shared hit=218
                                ->  Bitmap Index Scan on idx_customers_region  (cost=0.00..11.84 rows=1007 width=0) (actual time=0.075..0.075 rows=1007 loops=1)
                                      Index Cond: (region = 'MSK'::text)
                                      Buffers: shared hit=2
              ->  Index Scan using idx_order_items_order on order_items oi  (cost=0.42..3.50 rows=3 width=18) (actual time=0.006..0.009 rows=3 loops=411)
                    Index Cond: (order_id = o.id)
                    Buffers: shared hit=2466
Planning:
  Buffers: shared hit=35
Planning Time: 0.626 ms
Execution Time: 17.471 ms
```

</details>

Вместо Parallel Seq Scan orders/order_items появились Bitmap Heap Scan orders по idx_orders_created_at и Index Scan order_items по idx_order_items_order; добавился Nested Loop. У последнего индексного узла rows=3 и loops=411 — примерно 1 233 позиции. В параллельном Seq Scan order_items rows=200000 и loops=3 относятся к отдельным исполнениям, суммарно 600000 строк. Buffers сравниваются у верхнего узла: **7 553 → 4 477 shared hit**, read=0; показатели вложенных узлов нельзя складывать повторно. Planning Time — 0,504 → 0,626 мс. Разница оценок rows и actual rows сохранена в планах, не исправлена под эталон.

Частичный idx_orders_active из №7 занимает **90 112 байт** против **1 433 600 байт** у экспериментального полного status-индекса (меньше в 15,91 раза). Он покрывает 9 833 pending/processing, но не delivered. Составной (status, created_at) сначала использует равенство статуса, затем диапазон дат; время 1,344 → 0,921 мс, буферы 181 → 140. Это обоснование конкретных предикатов, а не утверждение, что индекс ускоряет любой запрос.

### Индексы и оптимизация запросов

Все 23 индекса public валидны и готовы. Девять индексов обслуживают PRIMARY KEY, три — UNIQUE; они нужны для целостности и не удаляются из-за малого idx_scan. Остальные перечислены ниже:

| Таблица | Индекс | Зачем нужен |
|---|---|---|
| customers | idx_customers_region | Отбор региона |
| customers | idx_customers_email_lower | Поиск LOWER(email) |
| orders | idx_orders_created_at | Отбор по времени |
| orders | idx_orders_customer_id | JOIN с клиентом |
| orders | idx_orders_active | Частичный B-tree для pending/processing |
| orders | idx_orders_status_created | B-tree (status, created_at), равенство статуса и диапазон дат |
| orders | idx_orders_total_amount | B-tree total_amount DESC, создан CONCURRENTLY в №10 |
| order_items | idx_order_items_order | JOIN и каскадные действия по order_id |
| order_items | idx_order_items_product | Отбор product_id; создан CONCURRENTLY в №7 |
| products | idx_products_name_lower | Поиск LOWER(name) |
| flyway_schema_history | flyway_schema_history_s_idx | Служебный индекс success |

Временный полный индекс orders(status) удалён после сравнения с частичным. Не объявленные FK не изображаются как реальные связи и не подменяются индексами.

**Исторические результаты №6–7**, а не повторные измерения после переименования:

| Эксперимент | До | После | Что сравнивается |
|---|---:|---:|---|
| JOIN с регионом MSK и датой, четыре индекса №6 | 195,840 мс | 17,471 мс | Третий EXPLAIN каждого варианта, 411 строк; ускорение **11,21 раза**, буферы 7 553 → 4 477 |
| Q1: предварительная агрегация заказов перед JOIN | 413,779 мс | 225,194 мс | Среднее пяти вызовов pg_stat_statements; снижение на 45,58% |
| Q1, третий EXPLAIN ANALYZE | 373,639 мс | 352,278 мс | Отдельный метод измерения; страницы 2 008 в обоих вариантах |
| pending, частичный индекс | 20,638 мс | 7,017 мс | Seq Scan → Bitmap; shared hit+read 3 717 → 1 646 |
| pending за 30 дней, составной индекс | 1,344 мс | 0,921 мс | Буферы 181 → 140 |
| order_items product_id=42, 596 строк | 51,670 мс | 4,667 мс | Parallel Seq Scan → Bitmap; буферы 5 000 → 572 |
| LOWER(email), функциональный индекс | 11,579 мс | 0,131 мс | Буферы 217 → 3 |

Для Q1 результаты 20 000 строк проверены на эквивалентность; временные блоки третьего плана уменьшились с 179/341 до 43/109 (read/written). Индекс не обязан ускорять любой запрос: планировщик учитывает долю выбираемых строк, стоимость доступа и статистику. Средние pg_stat_statements нельзя смешивать с отдельными Execution Time планов. Полные планы сохранены в [лабораторной №6](reports/lab06/lab06_report.md) и [№7](reports/lab07/lab_07_Епифанова.md).

### Autovacuum и обслуживание

| Таблица | vacuum scale factor | analyze scale factor | Статус |
|---|---:|---:|---|
| orders | 0.01 | 0.005 | Индивидуальные параметры из №7 сохранены |
| products и остальные | Значения сервера, без отдельной настройки | Значения сервера | Не подменены примером шаблона |

В №7 после примерно 1 000 обновлений стандартный порог очистки ещё не был достигнут. После настройки и суммарно примерно 5 000 версий autovacuum реально сработал: счётчик **1 → 2**, dead tuples → **0**. Это подтверждено наблюдением, а не ручным VACUUM под видом автоматического.

В №10 выполнены `vacuumdb --full --analyze --verbose` (**6,379 с**) и `reindexdb --concurrently --verbose` (**3,699 с**), оба с кодом 0. Размер базы **192 624 307 → 124 909 235 → 124 958 387 байт**. Первое уменьшение связано с переписыванием таблиц; после REINDEX не обещается дополнительное уменьшение каждого файла. VACUUM FULL требует окна обслуживания, а не относится к zero-downtime.

### PgBouncer

PgBouncer используется: localhost:6432, transaction, max_client_conn 200, default_pool_size **10**, reserve_pool_size **5**, SCRAM. Практическая конфигурация №7 сохранена вместо примерного пула 20 из шаблона. При проверке №10 сервис приложения видит через пул те же 9 833 заказа, что напрямую.

Проверка PID, количества заказов и pg_stat_ssl выполнена в одной явной транзакции под app_backend. Напрямую: PID 18284, 9 833 заказа, ssl=true, TLSv1.3, TLS_AES_256_GCM_SHA384; через пул: PID 18088, те же количество и параметры TLS. Клиентский psql с sslmode=verify-full также подтвердил TLSv1.3 на обоих портах. Через PgBouncer pg_stat_ssl описывает участок PgBouncer → PostgreSQL; клиентский участок подтверждён отдельно выводом psql.

Нагрузка №7: 50 клиентов, 4 потока, 30 секунд, одна роль app_backend и запрос подсчёта pending:

| Подключение | Backend-процессы | Транзакций | TPS | Средняя задержка, мс | Ошибок |
|---|---:|---:|---:|---:|---:|
| PgBouncer transaction | 10 | 194 973 | 6 551,870292 | 7,631 | 0 |
| PostgreSQL напрямую | 50 | 223 691 | 7 625,718366 | 6,557 | 0 |
| PgBouncer session | 15 | 190 961 | 6 422,865443 | 7,785 | 0 |

Цель пула достигнута сокращением backend-процессов с 50 до 10 — **на 80%**, `(50 − 10) / 50 × 100%`. Роста TPS на коротком запросе не было из-за дополнительного посредника и очереди. В session при 50 клиентах и максимум 15 серверах часть клиентов ждала освобождения соединения; отсутствие ошибок транзакций не доказывает равномерное обслуживание всех клиентов. Индивидуальная статистика и задержка очереди не измерялись.

Transaction mode не закрепляет backend за клиентом между транзакциями: сессионный SET может попасть другому клиенту, SQL PREPARE/EXECUTE — на разные backend. В №7 смена PID и ошибка 26000 проверены внутри контролируемых транзакций; session mode сохранял сессионное состояние. Подготовленные запросы протокола с max_prepared_statements — отдельная возможность, не гарантия для SQL-команды PREPARE. После экспериментов возвращён transaction.

## 6. Информационная безопасность

### Реальная запись pgAudit

Ниже — полная безопасная DDL-запись из сохранённого журнала эксперимента №8, без изменения времени и результата:

```text
2026-12-07 09:58:20 MSK [5696]: [12-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,5,1,DDL,DROP TABLE,TABLE,public.audit_test_table,DROP TABLE audit_test_table,<not logged>
```

Внешний префикс показывает время, PID 5696, пользователя, базу, приложение и адрес. SESSION — сессионный аудит, 5/1 — номер оператора/подоператора, DDL — класс, DROP TABLE — действие, TABLE и public.audit_test_table — объект. Далее указан реально выполненный SQL; `<not logged>` означает отсутствие вывода параметров. Объектный READ-аудит аналитика также подтверждён в [лабораторной №8](reports/lab08/lab_08_Епифанова.md#61-select-аналитика-оставляет-след). Таблица audit_log не является этим серверным журналом.

Результаты [лабораторной №8](reports/lab08/lab_08_Епифанова.md) и её [ИБ-чек-лист](reports/lab08/ib_checklist.md) сохранены; новая работа не меняла модель доступа.

| Компонент | Фактический статус |
|---|---|
| pgAudit | 17.2 для PG17, загружен вместе с pg_stat_statements; WRITE/DDL/ROLE, log_relation=on, log_parameter=off |
| Объектный аудит | eshop_auditor NOLOGIN, SELECT на customers/orders; READ дополняет сессионный аудит |
| TLS | Сервер включён; app_backend обязан использовать TLS; psql require успешно, disable отклонён в №8 |
| Проверка сервера | Текущие проверки используют verify-full и доверенный учебный сертификат |
| PgBouncer TLS | Клиентский TLS require, серверный verify-full; участки проверялись отдельно в №8 |
| pgcrypto | 1.3, AES-256 для телефонов; 20 000 заполненных BYTEA |
| Маскирование | У всех 20 000 клиентов phone='***'; исходный столбец сохранён |
| RLS | Шесть политик сохранены, контроль региона и активных заказов работает |
| Журналы | logging_collector, медленные запросы от 500 мс, log_lock_waits; рабочие логи вне проекта |

Перед маскированием в №8 все 20 000 расшифрованных телефонов точно совпали с исходными. В №10 сохранность шифротекста подтверждена отпечатком; повторная расшифровка с чтением рабочего ключа не требовалась. Ключ хранится вне базы и проекта с защитой Windows DPAPI. Восстановление зависит от исходного профиля Windows и его ключей защиты: копирования одного контейнера недостаточно.

`pg_stat_ssl` за PgBouncer показывает серверный участок, а не автоматически весь путь клиента. Require шифрует, но проверка подлинности сервера требует корректного доверия и проверки имени; в текущих проверках применяется verify-full. В №10 оба подключения app_backend дали TLS 1.3 / TLS_AES_256_GCM_SHA384 на участке до PostgreSQL.

**Ограничения:** в pg_hba.conf сохранены общие локальные правила trust для остальных ролей, а выше них — специальные правила SCRAM и обязательного TLS для app_backend. Поэтому SCRAM не обеспечен для всех локальных LOGIN-ролей; устранение trust требует отдельного согласования учётных данных. PgBouncer — фоновый процесс, автозапуск не настроен. Журналы ротируются, но независимый годовой архив не организован. Существует проверенная зашифрованная страховка из №8, однако не все исторические копии зашифрованы; дамп №10 ограничен ACL, а сам контейнер custom не является шифрованием. Маскирование текущих строк не уничтожает старые значения в прежних копиях, WAL и физических страницах.

**152-ФЗ:** в учебном примере рассматриваются обычные контактные данные; фактически используются синтетические значения. Ожидание преподавателя о третьем уровне защищённости объяснено в №8 с условиями Постановления №1119, а не как универсальное правило для любого интернет-магазина. Технические меры не означают полного юридического соответствия. Нужны правовое основание обработки, ответственный, локальные документы, оценка угроз, разграничение доступа, контроль и реагирование; их наличие у реальной организации не подтверждалось. Универсальный срок хранения любых журналов «ровно год» не заявляется.

## 7. Flyway-миграции

### Актуальный проект и порядок проверки

Единственный актуальный набор находится в корневом [migrations/](migrations/), конфигурация — [flyway.toml](flyway.toml). Каталог Flyway в reports/lab09 сохраняет историческую версию 004; его нельзя запускать против конечной схемы 008. Планы изменений и процедура проверки: [Migration Plan V003](reports/lab09/eshop-migrations/migration_plan_V003.md), [Migration Plan V004](reports/lab09/eshop-migrations/migration_plan_V004.md), [Deployment Runbook](reports/lab09/eshop-migrations/deployment_runbook.md).

Проект рассчитан на существующую учебную eshop с исходной схемой после лабораторных №2–8 и корректной историей baseline. Это не автономный установщик пустой базы: V001-файла нет. Перед первым baseline нужны исходная схема, роли, данные и расширения. В нашей конечной базе baseline повторно не выполняется.

Flyway 10.22 поддерживает FLYWAY_URL/FLYWAY_USER/FLYWAY_PASSWORD. До запуска задаётся JDBC URL с verify-full и своим путём к доверенному сертификату, например в локальном окружении Windows:

```powershell
$ca = (Resolve-Path 'C:\private\postgresql.crt').Path.Replace('\','/')
$env:FLYWAY_URL = 'jdbc:postgresql://localhost:5432/eshop?sslmode=verify-full&sslrootcert=' + [Uri]::EscapeDataString($ca)
$env:FLYWAY_USER = 'postgres'
# При парольной аутентификации FLYWAY_PASSWORD передаётся защищённым окружением,
# не строкой в файле или аргументом команды. Пример пути к сертификату заменяется локальным.
$flyway = 'C:\tools\flyway-10.22.0\flyway.cmd'
& $flyway '-configFiles=flyway.toml' info
if ($LASTEXITCODE -ne 0) { throw 'Ошибка info' }
& $flyway '-configFiles=flyway.toml' validate
if ($LASTEXITCODE -ne 0) { throw 'Ошибка validate: миграции не запускать' }
```

Команды выполняются из корня проекта через 5432, без PgBouncer. Включены cleanDisabled, validateOnMigrate, validateMigrationNaming; выключены baselineOnMigrate и outOfOrder. Снижение TLS-проверки при ошибке сертификата не допускается. Локальная проверка использует ранее согласованный административный доступ; наличие trust не объявляется промышленной рекомендацией. Контрольный migrate допустим только после проверки целевой базы и отсутствия неожиданных Pending.

Актуален только [проект лабораторной №10](flyway.toml), версия **008**. История содержит 10 строк. В №9 выполнен baseline существующей схемы версии 1: это не исполнявшийся файл V001.

| Версия / запись | Описание | Итоговый статус |
|---|---|---|
| Baseline 1 | Зафиксирована исходная схема | Baseline |
| V002 | add products category | Success |
| V003 | create promo codes | Success |
| R, первый вариант | orders summary view | Superseded |
| R, вариант №9 | orders summary view | Superseded |
| V004 | add customer loyalty points | Success, самостоятельное задание №9 |
| V005 | bad migration, попытка NOT NULL без заполнения | Отозвана; отсутствует в истории |
| V006 | fix manager id | Success |
| V007 | add confirmed at safe | Success |
| V008 | rename customer name | Success |
| R, вариант full_name | orders summary view | Success |

**Инцидент:** V005 завершилась SQLSTATE 23502. PostgreSQL откатил DDL; столбец не появился, Failed-запись не сохранилась, файл оставался Pending. После диагностики файл отозван, repair подтвердил отсутствие failed migration, затем применена корректирующая V006. Данные не восстанавливались через repair — их сохранность обеспечил транзакционный откат. Ручной DROP manager_id проверен только на восстановленной копии с ROLLBACK.

Скопированные V002–V004 побайтно совпадают с принятыми файлами №9. Их checksum **-1034127604 / 1878343713 / 269926385**; новые V006/V007/V008 — **1825195545 / -1419061566 / -73115890**. У актуальной R checksum **-1882844758**; изменение допустимо для repeatable. Полный фактический [info](reports/lab10/final_flyway_status.txt) и [основной отчёт №10](reports/lab10/lab_10_Епифанова.md#42-flyway-и-контрольный-запуск) содержат результаты проверки.

`validateOnMigrate = true`, `cleanDisabled = true`. Validate успешен, неожиданных Pending/Failed/Missing нет. Контрольный migrate: `No migration necessary`. Не выполнялись clean, ручное редактирование истории и автоматический repair без диагностики. Старый проект №9 не следует запускать против уже изменённой схемы 008: он сохранён как исторический этап.


### Фактический вывод flyway info

```text
Flyway Community Edition 10.22.0 by Redgate

See release notes here: https://rd.gt/416ObMi
Database: jdbc:postgresql://localhost:5432/eshop?sslmode=verify-full&sslrootcert=C%3A%2FDBA_private%2Flab8%2Ftls%2Fpostgresql.crt&ApplicationName=eshop_final (PostgreSQL 17.11)

You are not signed in to Flyway, to sign in please run auth
Schema version: 008

+------------+---------+-----------------------------+----------+---------------------+------------+----------+
| Category   | Version | Description                 | Type     | Installed On        | State      | Undoable |
+------------+---------+-----------------------------+----------+---------------------+------------+----------+
|            | 1       | initial_eshop_schema        | BASELINE | 2026-12-07 15:19:42 | Baseline   | No       |
| Versioned  | 002     | add products category       | SQL      | 2026-12-07 15:20:14 | Success    | No       |
| Versioned  | 003     | create promo codes          | SQL      | 2026-12-07 15:21:31 | Success    | No       |
| Repeatable |         | orders summary view         | SQL      | 2026-12-07 20:16:32 | Superseded |          |
| Repeatable |         | orders summary view         | SQL      | 2026-12-07 20:16:40 | Superseded |          |
| Versioned  | 004     | add customer loyalty points | SQL      | 2026-12-07 20:19:46 | Success    | No       |
| Versioned  | 006     | fix manager id              | SQL      | 2026-12-07 23:01:15 | Success    | No       |
| Versioned  | 007     | add confirmed at safe       | SQL      | 2026-12-07 23:02:07 | Success    | No       |
| Versioned  | 008     | rename customer name        | SQL      | 2026-12-07 23:03:46 | Success    | No       |
| Repeatable |         | orders summary view         | SQL      | 2026-12-07 23:03:47 | Success    |          |
+------------+---------+-----------------------------+----------+---------------------+------------+----------+
```

Формулировка критериев «V001–V008» адаптирована к реальному заданию: в [№9](https://github.com/sayr777/dba/blob/main/labs/lab_09/lab_09.md) выполнен baseline существующей схемы версии 1, а в [№10](https://github.com/sayr777/dba/blob/main/labs/lab_10/lab_10.md) неудачная V005 отозвана. Фиктивные V001/V005 и строки истории не создавались. Две исторические R имеют Superseded, актуальная — Success. В №9 действительно проверен checksum mismatch при временном изменении файла, затем исходный файл восстановлен. Validate сравнивает набор файлов с историей; R применяется повторно после изменения содержимого. Repair исправляет метаданные истории только после диагностики: он не откатывает DDL, не возвращает строки и не является восстановлением из копии.

## 8. Zero-downtime паттерны

### Сравнение DDL по расширенному шаблону

| Операция | Опасный или менее совместимый вариант | Подход с меньшим риском | Ограничения и реально выполненное |
|---|---|---|---|
| ADD NOT NULL | Добавить обязательный столбец без значений старых строк; длительное переписывание/проверка | Nullable → заполнение порциями → проверка → NOT NULL | V007 выполнена одной учебной транзакцией; блокировки остаются, production требует отдельных этапов |
| RENAME COLUMN | Прямой RENAME ломает старые запросы | Новый столбец → согласованная запись обоих → backfill → переключение приложения/зависимостей → поздний DROP | V008 и R выполнены, view сохранено; реальное приложение не развёртывалось и двухрелизный переход не испытывался |
| CREATE INDEX | Обычное построение блокирует запись | CREATE INDEX CONCURRENTLY вне транзакции | Реально создан idx_orders_total_amount, VALID/READY=true; возможны ожидания и INVALID после ошибки |
| DROP TABLE | Немедленный DROP, особенно CASCADE | Сначала исключить использование приложением, проверить зависимости/FK, сохранить копию, затем удалить в отдельном релизе | Только рассмотрено; сама финальная бизнес-таблица не удалялась. Переименование также требует совместимости и блокировки |
| ALTER COLUMN TYPE | Прямое изменение с переписыванием большой таблицы и несовместимостью клиентов | Новый столбец нужного типа → проверенное преобразование порциями → согласованная запись → переключение → поздний DROP | Только рассмотрено; типы финальных столбцов не менялись. Нужны место, проверка потерь/диапазонов и при необходимости согласованная пауза |

В этих рецептах «безопаснее» не означает «без блокировок». DROP TABLE требует сильной блокировки и проверки всех зависимых объектов; CASCADE не является способом скрыть их потерю. При изменении типа надо проверить преобразование каждого значения, ограничения, индексы, представления и совместимость приложений. VACUUM FULL — обслуживание с ACCESS EXCLUSIVE, не zero-downtime.

| Паттерн | Реальная учебная реализация | Ограничение production |
|---|---|---|
| Forward rollback | V005 отозвана, V006 заполнила manager_id=0 и ввела NOT NULL | Исправление выпускается новым номером; успешные V не переписываются |
| ADD NOT NULL | V007: nullable → временный DEFAULT → заполнение created_at → проверка → NOT NULL → DROP DEFAULT | Заполнение порциями и короткие DDL отдельно; учесть блокировки проверки |
| Переименование | V008: full_name, копирование и проверка, NOT NULL, переключение view, DROP name; R обновлена | Два релиза, совместимое приложение и согласованная запись обоих столбцов до удаления старого |
| Индекс | CREATE INDEX CONCURRENTLY total_amount DESC, VALID/READY=true | Вне транзакции, возможны ожидания и INVALID при ошибке |

В оригинальном примере DEFAULT now() заполняет старые строки, поэтому UPDATE WHERE IS NULL не копирует created_at. Это проверено на восстановленной базе с ROLLBACK и учтено в V007. Для V008 сохранены типы, ACL, комментарий и security_invoker представления; CASCADE не использовался.

Учебные V006–V008 выполняются транзакционно. ACCESS EXCLUSIVE удерживается до завершения транзакции, поэтому сам порядок шагов внутри одного файла не доказывает zero-downtime. В production нужны отдельные короткие релизы, проверка совместимости клиентов, ограничения времени ожидания, мониторинг и подготовленный откат. VACUUM FULL из части обслуживания заведомо требует окна недоступности таблицы.

Приложение необходимо обновить: INSERT orders должен задавать manager_id и confirmed_at без расчёта на DEFAULT, а операции customers — использовать full_name. В восстановленной копии старые INSERT дали реальные 23502 и 42703; новые записи под postgres, app_backend и управляющей ролью прошли. После ROLLBACK данные и последовательности не изменились. Проверка точного количества 20 000 клиентов в V008 относится к фиксированному учебному набору: в production сравнивают фактические количества и значения до/после переноса. Сама успешная миграция не редактировалась.

## 9. Выводы

В ходе курса пройден путь от исходной схемы и ролей до резервного копирования, проверок восстановления, диагностики блокировок, анализа планов, настройки пула, защиты данных и управляемых миграций. Практика показала, что правильная команда должна сопровождаться проверкой: читаемый дамп ещё не доказывает восстановление, включённый SSL — шифрование конкретного соединения, а успешная миграция — совместимость приложения.

Для дальнейшей работы полезны проверочные восстановления, контроль версий схемы, разделение прав и анализ фактических планов. Следующие улучшения среды — независимое хранение копий и WAL, защищённая замена оставшегося trust, автоматизация расписания и запуска пула, централизованное наблюдение и проверка производственных миграций под нагрузкой. Они обозначены как дальнейшие меры, а не выполненные работы.

Технические части десяти лабораторных и итоговые артефакты подготовлены. 
