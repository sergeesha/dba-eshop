# Лабораторная работа №2

## Роли, привилегии, схемы. Создание сквозного проекта eshop

**Студент:** Епифанова Татьяна  
**Группа:** ПИ 4-2  
**Среда:** Windows 10, PostgreSQL 17.11, DBeaver Community 26.2.0  

## 1. Цель работы

Подготовить учебную базу `eshop`, разделить права аналитика, приложения и администратора, проверить защиту строк RLS и выдачу привилегий для новых таблиц. Выполнить самостоятельное задание: настроить менеджера, ограничить чтение заказов приложением и представить ролевую иерархию в Mermaid.

Основание — оригинальное задание `dba-main/dba-main/labs/lab_02/lab_02.md`, включая части 1–4, самостоятельное задание и чек-лист.

## 2. Часть 1. База, схема и исходные данные

Подключение: `localhost:5432`, база `eshop`, `current_user = session_user = postgres`, PostgreSQL 17.11. Владелец базы и всех шести таблиц — `postgres`, схемы `public` — `pg_database_owner`.

Существующий [скриншот подключения DBeaver](screenshots/02_eshop_connection.png) соответствует повторной проверке через `psql`. Установочная структура сохранена в [01_schema.sql](sql/01_schema.sql), исходный набор — в [02_seed_if_empty.sql](sql/02_seed_if_empty.sql), запросы сверки — в [00_inventory.sql](sql/00_inventory.sql).

### 2.1. Структура

Созданы четыре основные таблицы: `customers` — покупатели, `products` — товары, `orders` — заказы, `order_items` — позиции заказов. Проверены все 29 столбцов шести таблиц, 6 первичных ключей, уникальность `customers.email`, 5 ограничений CHECK и 3 внешних ключа.

Типы, обязательность и значения по умолчанию совпадают с оригиналом: идентификаторы `BIGSERIAL`, цены `NUMERIC(10,2)`, сумма заказа `NUMERIC(12,2)`, время `TIMESTAMPTZ DEFAULT now()`. Цена и количество позиции положительны, остаток товара неотрицателен; статус заказа ограничен пятью значениями из задания. Связи:

| Внешний ключ | Ссылка | При удалении родительской строки |
|---|---|---|
| `orders.customer_id` | `customers.id` | NO ACTION |
| `order_items.order_id` | `orders.id` | CASCADE |
| `order_items.product_id` | `products.id` | NO ACTION |

Подлинные кадры DBeaver: [столбцы](screenshots/03_tables_and_columns.png), [внешние ключи](screenshots/06_foreign_keys.png). Действие CASCADE дополнительно подтверждено `pg_get_constraintdef`.

### 2.2. Данные и связи

| Таблица | Строк |
|---|---:|
| customers | 3 |
| products | 3 |
| orders | 3 |
| order_items | 4 |
| audit_log | 0 |
| price_history | 0 |

| ID клиента | Покупатель | Email | Регион | Заказ | Статус | Сумма, руб. |
|---:|---|---|---|---:|---|---:|
| 1 | Анна Петрова | anna@example.com | MSK | 1 | delivered | 91298.00 |
| 2 | Игорь Сидоров | igor@example.com | SPB | 2 | pending | 1299.00 |
| 3 | Мария Козлова | maria@example.com | MSK | 3 | processing | 3499.00 |

Телефоны сверены с оригиналом: `+7-900-111-22-33`, `+7-900-222-33-44`, `+7-900-333-44-55` соответственно.

| ID товара | Товар | Цена, руб. | Остаток |
|---:|---|---:|---:|
| 1 | Ноутбук | 89999.00 | 15 |
| 2 | Мышь | 1299.00 | 200 |
| 3 | Клавиатура | 3499.00 | 100 |

Позиции `(заказ, товар, количество, цена)` совпадают с оригиналом: `(1,1,1,89999)`, `(1,2,1,1299)`, `(2,2,1,1299)`, `(3,3,1,3499)`. Для всех трёх заказов `SUM(quantity * unit_price) = total_amount`: 91298.00, 1299.00 и 3499.00. Лишних тестовых покупателей и заказов нет; последовательности не сбрасывались.

### 2.3. ER-диаграмма DBeaver

Сохранённая диаграмма из DBeaver сверена с фактическими таблицами, столбцами и связями. `audit_log` и `price_history` нужны для части 4. Поле `price_history.product_id` не имеет FK: именно такая структура задана преподавателем.

![ER-диаграмма eshop, экспортированная из DBeaver](eshop_erd.png)

## 3. Часть 2. Роли и привилегии

Настройка — [03_roles_privileges.sql](sql/03_roles_privileges.sql); фактическая матрица проверена запросами из `00_inventory.sql`.

| Профиль NOLOGIN | Пользователь LOGIN, член профиля | Привилегии таблиц |
|---|---|---|
| eshop_readonly | analyst_ivanova | SELECT всех шести таблиц |
| eshop_app | app_backend | SELECT customers/products; SELECT, INSERT, UPDATE orders/order_items |
| eshop_report | analyst_petrov | SELECT всех шести таблиц |
| eshop_manager | отдельный LOGIN-пользователь по заданию не требуется | SELECT, INSERT, UPDATE всех шести таблиц |

Подтверждены CONNECT к базе и USAGE схемы. У приложения и менеджера есть USAGE всех шести последовательностей для получения SERIAL-идентификаторов. DELETE профилям не выдан. Учебные роли не имеют SUPERUSER, CREATEDB, CREATEROLE и BYPASSRLS.

### 3.1. Реальная проверка аналитика

В [05_tests.sql](sql/05_tests.sql) выполнены запросы с `SET LOCAL ROLE analyst_ivanova`. При регионе MSK SELECT вернул Анну и Марию. Попытка INSERT в `customers` действительно завершилась:

```text
SQLSTATE 42501: permission denied for table customers
```

Ошибка подтверждена [реальным кадром DBeaver](screenshots/13_analyst_insert_denied.png) и повторным тестом `05_tests.sql`. Тест выполняется через SET ROLE: `current_user = analyst_ivanova`, `session_user = postgres`; отдельная парольная аутентификация не проверялась. После проверки роль сброшена, транзакция отменена. [Обычные привилегии](screenshots/12_analyst_privileges.png): SELECT=true, INSERT=false.
### 3.2. Пункт 2.4: кто имеет права на orders

Оригинальный запрос к `information_schema.table_privileges` сохранён и выполнен в `00_inventory.sql`. Он вернул 15 строк, сгруппированных ниже:

| Получатель GRANT | Привилегии | is_grantable |
|---|---|---|
| postgres | SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER | YES |
| eshop_app | SELECT, INSERT, UPDATE | NO |
| eshop_manager | SELECT, INSERT, UPDATE | NO |
| eshop_readonly | SELECT | NO |
| eshop_report | SELECT | NO |

`postgres` — владелец таблицы. Профили не могут передавать полученные права. Пользователи наследуют их через членство, поэтому отдельные GRANT на Иванову и backend отсутствуют. RLS дополнительно ограничивает строки, доступные по SELECT.

## 4. Часть 3. Row-Level Security

Настройка — [04_rls_policies.sql](sql/04_rls_policies.sql), реальные проверки — [05_tests.sql](sql/05_tests.sql). RLS включён на `customers` и `orders`, FORCE RLS не включён.

Политика `customers_by_region`: `FOR SELECT TO eshop_readonly`, условие `region = current_setting('app.current_region', true)`. Параметр региона задаётся в текущей транзакции.

| current_user | app.current_region | Видимые покупатели | Строк |
|---|---|---|---:|
| analyst_ivanova | MSK | 1 — Анна Петрова; 3 — Мария Козлова | 2 |
| analyst_ivanova | SPB | 2 — Игорь Сидоров | 1 |
| postgres | не требуется | все исходные покупатели | 3 |

Реальные кадры DBeaver: [MSK — два клиента](screenshots/09_rls_analyst_msk.png), [SPB — один клиент](screenshots/10_rls_analyst_spb.png). Результаты совпали с повторными запросами `psql`.
GRANT разрешает саму операцию над таблицей, RLS определяет доступные строки. При включённом RLS и отсутствии подходящей политики строки скрыты. Поэтому у `analyst_ivanova` SELECT на `orders` разрешён, но видимых заказов **0**; у `app_backend` SELECT на `customers` разрешён, но видимых клиентов **0**. Для этих сочетаний оригинал не предусматривает дополнительных политик. Это ограничение учебной модели, а не отсутствие обычного GRANT. Регион задаёт сам сеанс: такой пример иллюстрирует RLS, но сам по себе не удостоверяет регион пользователя.

Несмотря на заголовок пункта 3.3, по тексту оригинала RLS оставлен включённым. `postgres` обходит его как суперпользователь; состояние сохранено для следующих лабораторных.

## 5. Часть 4. ALTER DEFAULT PRIVILEGES

В `public` проверены default ACL именно владельца `postgres`:

| Будущие объекты postgres в public | Кому выдаются права автоматически |
|---|---|
| Таблицы | eshop_readonly: SELECT; eshop_report: SELECT; eshop_manager: SELECT, INSERT, UPDATE |
| Последовательности | eshop_manager: USAGE |

Default privileges действуют для объектов указанного создателя в указанной схеме и не исправляют права уже существующих таблиц. `GRANT ON ALL TABLES` выдаёт права таблицам, существующим на момент команды. Поэтому нужны и явные права на текущие таблицы, и default privileges на будущие.

`public.audit_log` и `public.price_history` существуют в точной структуре оригинала. Поскольку они и их права уже имелись, безопасная повторная демонстрация выполнена в обычной изолированной схеме `lab02_acl_demo_20261202`, без отзыва действующих прав в `public`. Скрипт — [06_default_privileges_demo.sql](sql/06_default_privileges_demo.sql).

| Шаг по оригиналу | Реальная проверка | Результат |
|---|---|---|
| Default SELECT для readonly, затем создание audit_log | SELECT под analyst_ivanova | Выполнен, 0 строк; в ACL есть eshop_readonly=r |
| GRANT SELECT ON ALL TABLES для report | SELECT существующего audit_log под analyst_petrov | Выполнен, 0 строк |
| После GRANT создана price_history | Фактический SELECT под analyst_petrov | 42501: permission denied for table price_history; has_table_privilege=false |
| Явный GRANT на price_history | Повторный SELECT под analyst_petrov | Выполнен, 0 строк |
| Default SELECT для report, затем новая future_table | SELECT под analyst_petrov и проверка ACL | Выполнен, 0 строк; eshop_report=r |
| ROLLBACK | to_regnamespace(...) IS NULL | true; пробных объектов не осталось |

Фрагменты фактического вывода `psql` из `06_default_privileges_demo.sql` (промежуточные команды опущены):

```text
 before_grant
--------------
 f

NOTICE: Ожидаемый отказ SELECT: SQLSTATE 42501, permission denied for table price_history

  current_user  | after_explicit_grant
----------------+----------------------
 analyst_petrov |                    0

  current_user  | after_default_grant
----------------+---------------------
 analyst_petrov |                   0

 current_user | demo_removed
--------------+--------------
 postgres     | t
```

Ноль в `after_explicit_grant` и `after_default_grant` — количество строк: доступ к пустой таблице разрешён. `before_grant = false` и реальная ошибка 42501 подтверждают отказ до выдачи прав. После ROLLBACK пробная схема отсутствует, права `public` сохранены.

## 6. Самостоятельное задание

### 6.1. Менеджер

`eshop_manager` имеет SELECT, INSERT, UPDATE на все шесть таблиц и USAGE последовательностей. На каждой таблице проверено `SELECT/INSERT/UPDATE/DELETE = true/true/true/false`.

На `customers` и `orders` действуют разрешающие политики `customers_manager_all` и `orders_manager_all` с `USING (true), WITH CHECK (true)`. FOR ALL в политике не выдаёт отсутствующую привилегию DELETE и не включает BYPASSRLS.

Под `SET LOCAL ROLE eshop_manager` прочитаны все 3 клиента и 3 заказа, добавлены и изменены тестовые строки **во всех шести таблицах**. Фрагменты фактического вывода `05_tests.sql` (часть строк опущена):

```text
 current_user  | manager_customers
---------------+-------------------
 eshop_manager |                 3

   id   |        name
--------+--------------------
 -20002 | Проверка менеджера
(1 row)
INSERT 0 1

   id   | phone
--------+-------
 -20002 | test
(1 row)
UPDATE 1

 products | items | audit | prices
----------+-------+-------+--------
        1 |     1 |     1 |      1
```

Первые INSERT/UPDATE относятся к `customers`; аналогичные операции выполнены для остальных пяти таблиц. Последняя строка подтверждает наличие тестовых строк в products/order_items/audit_log/price_history перед откатом. Все изменения отменены ROLLBACK. Явные отрицательные id позволяют не расходовать последовательности.

### 6.2. Заказы backend

SELECT-политика `orders_select_pending_processing` назначена `eshop_app`, членом которой является `app_backend`. Результат под `app_backend`:

| Заказ | Клиент | Статус | Сумма, руб. |
|---:|---:|---|---:|
| 2 | 2 | pending | 1299.00 |
| 3 | 3 | processing | 3499.00 |

Заказ 1 со статусом delivered скрыт. Результат подтверждён [реальным кадром DBeaver](screenshots/11_rls_backend_orders.png). INSERT/UPDATE-политики имеют разрешающие условия `true`; чтение ограничивает отдельная SELECT-политика.

Проверено влияние SELECT-политики на запись:

| Операция backend | Результат |
|---|---|
| INSERT заказа shipped без RETURNING | INSERT 0 1; последующий SELECT этой строки — 0 строк |
| UPDATE суммы видимого pending-заказа | UPDATE 1, сумма временно 1300.00 |
| UPDATE суммы delivered-заказа | UPDATE 0 — строка скрыта |
| UPDATE pending → shipped | 42501: new row violates row-level security policy for table "orders" |

Последний эффект обусловлен проверкой видимости новой строки SELECT-политикой PostgreSQL. Отдельного ограничения статусов записи больше нет. Все тесты откатились; исходные статусы и суммы восстановлены.

### 6.3. Ролевая иерархия

Актуальная диаграмма — [role_model.mermaid](role_model.mermaid). Стрелки «член роли» показывают членство, пунктирные связи — действие RLS. `postgres` показан отдельно как суперпользователь. `manager_smirnov` — необязательный LOGIN-пользователь существующей локальной конфигурации, член `eshop_manager`. Он не предусмотрен обязательным заданием и не создаётся установочными SQL-скриптами. Для проверки менеджера использован SET ROLE eshop_manager; новые пользователи не создавались.

### Диаграмма Mermaid

```mermaid
flowchart TB
    PG(["postgres · LOGIN<br/>суперпользователь и владелец таблиц<br/>обходит RLS; членство в профилях не требуется"])
    subgraph Profiles["Профили NOLOGIN"]
        RO["eshop_readonly<br/>SELECT всех таблиц<br/>включая будущие таблицы postgres в public"]
        APP["eshop_app<br/>SELECT customers и products<br/>SELECT, INSERT, UPDATE orders и order_items<br/>USAGE последовательностей"]
        REP["eshop_report<br/>SELECT всех текущих и будущих<br/>таблиц postgres в public"]
        MAN["eshop_manager<br/>SELECT, INSERT, UPDATE всех таблиц<br/>USAGE последовательностей; без DELETE"]
    end
    subgraph Users["Пользователи LOGIN"]
        AI(["analyst_ivanova"])
        AB(["app_backend"])
        AP(["analyst_petrov"])
        MS(["manager_smirnov<br/>необязательная локальная LOGIN-роль<br/>установочными SQL не создаётся"])
    end
    AI -->|"член роли"| RO
    AB -->|"член роли"| APP
    AP -->|"член роли"| REP
    MS -->|"член роли"| MAN
    RO -.->|"RLS customers"| REGION["регион app.current_region"]
    APP -.->|"RLS SELECT orders"| STATUS["pending или processing"]
    MAN -.->|"RLS customers и orders"| ALLROWS["все строки разрешённых операций"]
```



## 7. Воспроизводимость и итоговое состояние

Установка в пустой учебной БД под `postgres`: **01 → 02 → 03 → 04**; проверки: **05 → 06 → 00**. Скрипт `02` наполняет только пустые таблицы. На готовой `eshop` достаточно проверок: повторять установку не требуется. Порядок установки ранее проверен с чистой схемой в отдельной БД, которая затем удалена. Проверки доступа выполняются через SET ROLE; пароли в файлах не хранятся.

Страховочный Custom-дамп хранится вне проекта: `%TEMP%\codex-lab02-20261202\eshop_before_review.dump`, **31991 байт**; его полное восстановление проверено. Разовые операции очистки завершены; `00_inventory.sql` содержит только актуальные запросы проверки.

Итог: в `public` ровно 6 таблиц задания; данные — **3 клиента, 3 товара, 3 заказа, 4 позиции**; `audit_log` и `price_history` пусты. Суммы заказов совпадают с позициями. RLS включён на `customers` и `orders`, тестовых строк, пробных таблиц и незавершённых транзакций нет.

Сохранены подлинная ERD и восемь кадров DBeaver, включая новые доказательства MSK, backend и отказа INSERT. Для менеджера и DEFAULT PRIVILEGES фактические фрагменты `psql` приведены непосредственно в отчёте. Обязательных неподтверждённых требований нет; `eshop` готова к ЛР3, её выполнение не начиналось.

## 8. Чек-лист преподавателя

- [x] База eshop создана, 4 таблицы с данными — раздел 2, SQL 00–02.
- [x] Роли eshop_readonly, eshop_app, analyst_ivanova, app_backend созданы — раздел 3, SQL 00 и 03.
- [x] analyst_ivanova может выполнять SELECT, но не INSERT на customers — реальная ошибка 42501, SQL 05.
- [x] RLS включён: analyst_ivanova с app.current_region='MSK' видит 2 клиента из 3 — раздел 4, SQL 05.
- [x] ERD схемы сгенерирована в DBeaver — eshop_erd.png, раздел 2.3.

Дополнительно выполнены все шаги части 4 и три самостоятельных пункта: действующие права менеджера, фильтрация заказов backend и Mermaid-иерархия. Относительные ссылки, чтение PNG и соответствие отчёта фактической БД проверены.

## 9. Вывод

База eshop подготовлена по исходной схеме и набору данных. Роли разделяют чтение и запись; RLS ограничивает видимые строки, а default privileges обеспечивают права на будущие объекты. Положительные и отрицательные проверки выполнены под нужными ролями с откатом тестовых изменений. Состояние базы сохранено для следующей лабораторной. 


