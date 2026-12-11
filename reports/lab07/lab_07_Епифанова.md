# Лабораторная работа №7

## Индексы, autovacuum, PgBouncer для eshop

**Студент:** Епифанова Татьяна  
**Группа:** ПИ 4-2  
**Среда:** Windows 10, PostgreSQL 17.11, DBeaver Community 26.2.0, PgBouncer 1.26.1

## 1. Цель, источники и безопасность

Исследовать обычные, частичные, составные и функциональные индексы; проверить автоматическую очистку orders; настроить пул соединений и сравнить его режимы на реальной нагрузке.

Основание — [оригинальная ЛР7](https://github.com/sayr777/dba/blob/main/labs/lab_07/lab_07.md), [LAB_07.md](https://github.com/sayr777/dba/blob/main/labs/lab_07/lab_07.md), [лекция №9](https://github.com/sayr777/dba/blob/main/lectures/lec_09/lec_09.md), [шаблон обоснования](https://github.com/sayr777/dba/blob/main/student-work/templates/lab_07_pgbouncer_justification.md), [инструкция установки](https://github.com/sayr777/dba/blob/main/wiki/tools/pgbouncer.md). Использованы принятые материалы [ЛР2](../lab02/lab_02_Епифанова.md), [ЛР5](../lab05/lab_05_Епифанова.md) и [ЛР6](../lab06/lab_06_Епифанова.md). Файлы работ №1–6 не изменялись, Git не использовался.

Проверены localhost:5432/eshop, рабочая роль и владелец postgres, служба postgresql-x64-17, сервер и утилиты 17.11. Команды преподавателя для PostgreSQL 18 адаптированы заменой пути bin на `C:\Program Files\PostgreSQL\17\bin`; переустановка и перезапуск PostgreSQL не потребовались. Перед опытами на C: было **860205527040 байт** свободного места.

Исходный набор: customers/products/orders/order_items/audit_log/price_history = **20000/1000/200000/600000/0/0**. Проверены pg_stat_statements 1.11, 11 индексов, включая четыре индекса ЛР6, 15 ограничений, последовательности, роли, ACL и шесть политик RLS. Индексов status перед частью 1 не было.

До массового UPDATE создан custom-дамп **`C:\backup\eshop\lab07\pre_lab7.dump`**, размер **10563625 байт**, 80 записей TOC. SHA-256:

```text
4284ACB2F02587AAFB12C9962B96FB8C8A4A8086D430629AA118DC3967EBB59E
```

Дамп реально восстановлен в отдельную eshop_lab7_safety_check. Упорядоченные отпечатки всех шести таблиц и схема совпали с источником; после проверки принадлежности эта временная БД удалена. Остальные базы не затрагивались. Основные команды:

```powershell
$pg = 'C:\Program Files\PostgreSQL\17\bin'
$copy = 'C:\backup\eshop\lab07'
& "$pg\pg_dump.exe" -w -h localhost -U postgres -d eshop -Fc -f "$copy\pre_lab7.dump"
& "$pg\pg_restore.exe" --list "$copy\pre_lab7.dump"
& "$pg\createdb.exe" -w -h localhost -U postgres eshop_lab7_safety_check
& "$pg\pg_restore.exe" -w -h localhost -U postgres -d eshop_lab7_safety_check --exit-on-error "$copy\pre_lab7.dump"
# Сравнение схемы и данных, затем удаление только проверенной временной БД.
& "$pg\dropdb.exe" -w -h localhost -U postgres eshop_lab7_safety_check
```

SQL выполнялся через psql и DBeaver. Для частей 0–2 использованы postgres и Auto-Commit; в меню DBeaver проверено, что Smart commit mode выключен. VACUUM и CREATE INDEX CONCURRENTLY выполнялись вне транзакционного блока. Для сравнения EXPLAIN каждый вариант запускался трижды, ниже сохранён **третий запуск**. Времена зависят от кэша и нагрузки; shared hit+read сравниваются отдельно, буферы вложенных узлов повторно не суммируются.

| Файл SQL | Назначение и порядок |
|---|---|
| [01_prepare_data.sql](sql/01_prepare_data.sql) | Исходный контроль и проверка страховочной БД → redistribute один раз → итоговая сверка |
| [02_indexes.sql](sql/02_indexes.sql) | Части 1.1–1.7 по порядку, затем функциональный индекс самостоятельного задания |
| [03_autovacuum.sql](sql/03_autovacuum.sql) | Исходные параметры → 1000 обновлений и ожидание → настройка → ещё 4000 и наблюдение → ручная очистка |
| [04_pgbouncer_tests.sql](sql/04_pgbouncer_tests.sql) | SCRAM, RLS, запрос нагрузки, мониторинг, команды отдельных клиентов и административной консоли |

Файлы запускаются **по именованным блокам**, не целиком: есть разовые UPDATE, создание/удаление учебного индекса и команды разных сеансов. Подготовка SQL и оформления выполнена с помощью ИИ; приведённые результаты реально получены на локальном стенде.

## 2. Часть 0. Подготовка данных

Выполнен точный скрипт оригинала: setseed(0.42), одно random() на строку в подзапросе, UPDATE 200000, затем VACUUM ANALYZE orders. Повторное наполнение ЛР6 и ручная подгонка не понадобились.

| Статус | Ожидаемая доля | Эталон | Фактически |
|---|---:|---:|---:|
| delivered | 85% | 170033 | 170033 |
| cancelled | 5% | 10098 | 10098 |
| shipped | 5% | 10036 | 10036 |
| processing | 3% | 5911 | 5911 |
| pending | 2% | 3922 | 3922 |

Все пять количеств совпали точно. Проценты — вероятности генератора, поэтому отдельные фактические доли могут немного отличаться от целых процентов.

![Распределение статусов в DBeaver](screenshots/01_status_distribution.png)

## 3. Часть 1. Индексы

### 3.1. Без индекса, полный и частичный B-tree (1.1–1.3)

Исходный запрос — SELECT * FROM orders WHERE status='pending'. Создан полный idx_orders_status, после измерения удалён только он; вместо него создан idx_orders_active по status с условием IN ('pending','processing').

| Вариант | Фактический узел и индекс | Строк результата | hit / read | Execution Time, мс |
|---|---|---:|---|---:|
| Без status-индекса | Seq Scan | 3922 | 3717 / 0 | 20,638 |
| Полный B-tree | Bitmap Heap/Index Scan, idx_orders_status | 3922 | 1647 / 0 | 12,329 |
| Частичный B-tree | Bitmap Heap/Index Scan, idx_orders_active | 3922 | 1646 / 0 | 7,017 |
| delivered при частичном индексе | Seq Scan | 170033 | 3717 / 0 | 30,378 |

В исходном плане loops=1, **Rows Removed by Filter=196078**, то есть таблица прочитана целиком ради 1,961% заказов. Полный индекс ускорил третий запуск примерно в 1,67 раза. Bitmap Scan сначала собирает адреса строк, затем читает 1641 heap-страницу по порядку; это дешевле случайного поиска каждой строки отдельно.

Размер полного индекса — **1433600 байт (1400 КиБ)**, частичного — **90112 байт (88 КиБ)**, в **15,91 раза меньше**. Частичный содержит только 9833 активных заказа. Его буферный объём запроса почти такой же, как у полного: разница времени 12,329/7,017 мс не объясняется одним только размером индекса и не гарантирована при каждом запуске. Для delivered частичный индекс непригоден: нужных строк в нём нет, а сам запрос возвращает около 85% таблицы.

<details><summary>План без status-индекса</summary>

```text
Seq Scan on orders  (cost=0.00..6217.00 rows=4020 width=39) (actual time=1.981..20.456 rows=3922 loops=1)
  Filter: (status = 'pending'::text)
  Rows Removed by Filter: 196078
  Buffers: shared hit=3717
Planning:
  Buffers: shared hit=101
Planning Time: 4.690 ms
Execution Time: 20.638 ms
```

</details>

<details><summary>План с полным B-tree</summary>

```text
Bitmap Heap Scan on orders  (cost=47.58..3976.59 rows=4020 width=39) (actual time=1.271..11.618 rows=3922 loops=1)
  Recheck Cond: (status = 'pending'::text)
  Heap Blocks: exact=1641
  Buffers: shared hit=1647
  ->  Bitmap Index Scan on idx_orders_status  (cost=0.00..46.57 rows=4020 width=0) (actual time=0.701..0.702 rows=3922 loops=1)
        Index Cond: (status = 'pending'::text)
        Buffers: shared hit=6
Planning:
  Buffers: shared hit=122
Planning Time: 9.786 ms
Execution Time: 12.329 ms
```

</details>

<details><summary>План pending с частичным индексом</summary>

```text
Bitmap Heap Scan on orders  (cost=51.44..3980.45 rows=4020 width=39) (actual time=0.578..6.689 rows=3922 loops=1)
  Recheck Cond: (status = 'pending'::text)
  Heap Blocks: exact=1641
  Buffers: shared hit=1646
  ->  Bitmap Index Scan on idx_orders_active  (cost=0.00..50.43 rows=4020 width=0) (actual time=0.324..0.324 rows=3922 loops=1)
        Index Cond: (status = 'pending'::text)
        Buffers: shared hit=5
Planning:
  Buffers: shared hit=129
Planning Time: 7.985 ms
Execution Time: 7.017 ms
```

</details>

<details><summary>План delivered с частичным индексом</summary>

```text
Seq Scan on orders  (cost=0.00..6217.00 rows=170200 width=39) (actual time=2.185..25.926 rows=170033 loops=1)
  Filter: (status = 'delivered'::text)
  Rows Removed by Filter: 29967
  Buffers: shared hit=3717
Planning:
  Buffers: shared hit=126
Planning Time: 5.006 ms
Execution Time: 30.378 ms
```

</details>

### 3.2. Составной индекс (1.4)

Оригинальный запрос дополнен условием created_at>=now()-interval '30 days'. До составного индекса уже существовали idx_orders_created_at из ЛР6 и частичный idx_orders_active. После этого создан idx_orders_status_created(status,created_at).

| Вариант | Узел и индекс | Строк | hit+read | Execution Time, мс |
|---|---|---:|---:|---:|
| Одностолбцовые | Bitmap Heap Scan + BitmapAnd двух индексов | 136 | 181 | 1,344 |
| Составной | Index Scan idx_orders_status_created | 136 | 140 | 0,921 |

Равенство по status ставится первым, диапазон created_at — вторым. Так нужный диапазон pending находится внутри одной группы ключей. BitmapAnd сначала прочитал 3922 записи активного статуса и 7533 недавних заказа; составной индекс сразу отобрал 136 подходящих строк. Ускорение третьего запуска — около 1,46 раза, обращений к буферам меньше на 22,65%. Оценка составного плана — 152 строки, фактически 136, loops=1. Опциональный обратный индекс не создавался.

```text
Bitmap Heap Scan on orders  (cost=275.81..785.35 rows=152 width=39) (actual time=0.844..1.235 rows=136 loops=1)
  Recheck Cond: ((status = 'pending'::text) AND (created_at >= (now() - '30 days'::interval)))
  Heap Blocks: exact=132
  Buffers: shared hit=181
  ->  BitmapAnd  (cost=275.81..275.81 rows=152 width=0) (actual time=0.807..0.808 rows=0 loops=1)
        Buffers: shared hit=49
        ->  Bitmap Index Scan on idx_orders_active  (cost=0.00..50.43 rows=4020 width=0) (actual time=0.213..0.213 rows=3922 loops=1)
              Index Cond: (status = 'pending'::text)
              Buffers: shared hit=5
        ->  Bitmap Index Scan on idx_orders_created_at  (cost=0.00..225.05 rows=7550 width=0) (actual time=0.538..0.538 rows=7533 loops=1)
              Index Cond: (created_at >= (now() - '30 days'::interval))
              Buffers: shared hit=44
Planning:
  Buffers: shared hit=140
Planning Time: 5.019 ms
Execution Time: 1.344 ms
```

```text
Index Scan using idx_orders_status_created on orders  (cost=0.42..428.38 rows=152 width=39) (actual time=0.072..0.847 rows=136 loops=1)
  Index Cond: ((status = 'pending'::text) AND (created_at >= (now() - '30 days'::interval)))
  Buffers: shared hit=140
Planning:
  Buffers: shared hit=155
Planning Time: 8.877 ms
Execution Time: 0.921 ms
```

![Дополнительный реальный запуск плана с составным индексом в DBeaver](screenshots/02_indexes_comparison.png)

На кадре — отдельный запуск с Execution Time 0,467 мс; он не подменяет третий запуск таблицы.

### 3.3. CREATE INDEX CONCURRENTLY (1.5)

Запрос преподавателя: count(*),sum(quantity) по order_items.product_id=42. Индекс idx_order_items_product создан **CONCURRENTLY отдельной командой вне BEGIN**, без ошибки. Проверены indisvalid=true и indisready=true; повторное построение не требовалось.

| Вариант | Сканирование | Подходящих позиций | hit / read | Execution Time, мс |
|---|---|---:|---|---:|
| До индекса | Parallel Seq Scan, 2 workers | 596 | 1641 / 3359 | 51,670 |
| После | Bitmap Heap/Index Scan idx_order_items_product | 596 | 572 / 0 | 4,667 |

В параллельном узле actual rows=199 и Rows Removed by Filter=199801 показаны **в среднем на цикл**, loops=3. Их умножение даёт приблизительный результат из-за округления; после индекса точное число совпадений — 596. Агрегат возвращает одну итоговую строку. Чтение уменьшилось с 5000 до 572 обращений (примерно в 8,74 раза), третий запуск ускорился примерно в 11,07 раза. До индекса были промахи кэша, поэтому весь выигрыш времени нельзя приписать только способу доступа. Размер нового индекса — **4292608 байт (4192 КиБ)**.

```text
Finalize Aggregate  (cost=9126.47..9126.48 rows=1 width=16) (actual time=47.065..51.515 rows=1 loops=1)
  Buffers: shared hit=1641 read=3359
  ->  Gather  (cost=9126.24..9126.45 rows=2 width=16) (actual time=46.892..51.506 rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=1641 read=3359
        ->  Partial Aggregate  (cost=8126.24..8126.26 rows=1 width=16) (actual time=21.740..21.741 rows=1 loops=3)
              Buffers: shared hit=1641 read=3359
              ->  Parallel Seq Scan on order_items  (cost=0.00..8125.00 rows=249 width=4) (actual time=1.032..21.676 rows=199 loops=3)
                    Filter: (product_id = 42)
                    Rows Removed by Filter: 199801
                    Buffers: shared hit=1641 read=3359
Planning:
  Buffers: shared hit=81
Planning Time: 2.428 ms
Execution Time: 51.670 ms
```

```text
Aggregate  (cost=1707.23..1707.24 rows=1 width=16) (actual time=4.339..4.340 rows=1 loops=1)
  Buffers: shared hit=572
  ->  Bitmap Heap Scan on order_items  (cost=9.05..1704.24 rows=597 width=4) (actual time=0.490..4.122 rows=596 loops=1)
        Recheck Cond: (product_id = 42)
        Heap Blocks: exact=565
        Buffers: shared hit=572
        ->  Bitmap Index Scan on idx_order_items_product  (cost=0.00..8.90 rows=597 width=0) (actual time=0.293..0.294 rows=596 loops=1)
              Index Cond: (product_id = 42)
              Buffers: shared hit=7
Planning:
  Buffers: shared hit=98
Planning Time: 6.983 ms
Execution Time: 4.667 ms
```

### 3.4. Индекс LOWER(email) (1.6)

Создан idx_customers_email_lower ON customers(LOWER(email)), выполнен ANALYZE customers. Все три обязательных сравнения:

| Условие | Узел и индекс | Найдено | hit/read | Execution Time, мс |
|---|---|---:|---|---:|
| LOWER(email)=LOWER('C42@Example.com'), до | Seq Scan | 1 | 217/0 | 11,579 |
| То же, после | Index Scan idx_customers_email_lower | 1 | 3/0 | 0,131 |
| email='C42@Example.com' | Index Scan customers_email_key | 0 | 2/0 | 0,249 |

Обычный UNIQUE-индекс хранит исходный email и подходит для точного сравнения. Индекс по выражению хранит LOWER(email) и подходит запросу с тем же выражением. Без LOWER заглавная C не совпадает с сохранённой строчной c; нулевой результат ожидаем и сохранён.

<details><summary>Все три плана поиска email</summary>

```text
Seq Scan on customers  (cost=0.00..517.00 rows=100 width=88) (actual time=0.081..11.496 rows=1 loops=1)
  Filter: (lower(email) = 'c42@example.com'::text)
  Rows Removed by Filter: 19999
  Buffers: shared hit=217
Planning:
  Buffers: shared hit=104
Planning Time: 8.163 ms
Execution Time: 11.579 ms
```

```text
Index Scan using idx_customers_email_lower on customers  (cost=0.29..8.30 rows=1 width=88) (actual time=0.029..0.029 rows=1 loops=1)
  Index Cond: (lower(email) = 'c42@example.com'::text)
  Buffers: shared hit=3
Planning:
  Buffers: shared hit=124
Planning Time: 3.692 ms
Execution Time: 0.131 ms
```

```text
Index Scan using customers_email_key on customers  (cost=0.29..8.30 rows=1 width=88) (actual time=0.064..0.065 rows=0 loops=1)
  Index Cond: (email = 'C42@Example.com'::text)
  Buffers: shared hit=2
Planning:
  Buffers: shared hit=124
Planning Time: 7.200 ms
Execution Time: 0.249 ms
```

</details>

### 3.5. Неиспользуемые индексы (1.7)

Оригинальный запрос к pg_stat_user_indexes с idx_scan=0 и исключением UNIQUE/индексов ограничений вернул **0 строк**. Индексы специально ради этого не сбрасывались и не удалялись. Поле stats_reset базы — NULL; это не подтверждает длительность наблюдения в несколько недель. Даже при idx_scan=0 короткого периода недостаточно для решения об удалении: индекс может обслуживать редкий отчёт, FK или ограничение. Обязательные индексы сохранены.

## 4. Часть 2. Autovacuum

Исходно orders.reloptions=NULL, глобальные vacuum/analyze scale_factor=0.2/0.1, оба threshold=50, autovacuum_naptime=60 с. Для 200000 строк пороги: VACUUM **40050**, ANALYZE **20050**. После настройки orders на 0.01/0.005 — **2050 / 1050** соответственно.

Выполнены точные UPDATE преподавателя: created_at+1 second WHERE id%200=0 (**1000 строк**) и затем WHERE id%50=0 (**4000 строк**). Второй набор включает первый: 1000 заказов получили +2 с, ещё 3000 — +1 с. Количество заказов и статусы от этого не изменились.

| Этап | Техническая метка SQL, +03 | n_live_tup | n_dead_tup | autovacuum_count |
|---|---|---:|---:|---:|
| До обновлений | 2026-12-06 22:21:59.411582 | 200000 | 0 | 1 |
| После 1000 обновлений, ожидание более 2 минут | 2026-12-06 22:24:01.931652 | 200000 | 1000 | 1 |
| После ещё 4000, сразу | 2026-12-06 22:24:02.289523 | 200000 | 5000 | 1 |
| После автоматической очистки и наблюдения | 2026-12-06 22:26:10.702411 | 200000 | 0 | **2** |

Настройки сохранены для orders: autovacuum_vacuum_scale_factor=0.01, autovacuum_analyze_scale_factor=0.005. Автоматический VACUUM подтверждён **до ручной очистки**: last_autovacuum=2026-12-06 22:24:50.201381+03, last_autoanalyze=2026-12-06 22:24:50.608316+03. pg_stat_progress_vacuum и autovacuum worker проверялись каждые несколько секунд, но короткую фазу в снимках поймать не удалось. Это не заменяется вымышленным PID: рост счётчика и серверный журнал прямо подтверждают запуск.

Фрагменты настоящей записи журнала `C:\PostgreSQL_data\log\postgresql-2026-12-04.log`:

```text
2026-12-06 22:24:50 MSK [11708]: [1-1] user=,db=,app=,client= LOG:  automatic vacuum of table "eshop.public.orders": index scans: 1
...
index scan needed: 1790 pages from table (48.16% of total) had 5000 dead item identifiers removed
```

Затем реально выполнены VACUUM (ANALYZE,VERBOSE) orders и предусмотренная проверка всей базы:

```powershell
& "$pg\vacuumdb.exe" -w -h localhost -U postgres -d eshop --analyze --verbose
```

Вывод ручного VACUUM: scanned 3717 of 3717 pages, 200000 live rows, 0 dead rows. После двух ручных запусков vacuum_count=3, autovacuum_count остался **2**: ручная очистка не выдана за автоматическую.

![Итоговые счётчики orders в DBeaver](screenshots/03_autovacuum.png)

## 5. Часть 3. PgBouncer

### 5.1. Установка и конфигурация (3.1–3.4)

PgBouncer ранее не был установлен. Скачан [официальный Windows-релиз 1.26.1](https://github.com/pgbouncer/pgbouncer/releases/tag/pgbouncer_1_26_1); SHA-256 совпал с [опубликованным для архива](https://github.com/pgbouncer/pgbouncer/releases/expanded_assets/pgbouncer_1_26_1):

```text
5D3FA0BC9BD40F8845655F50A9BAFD315DB9E9AC51EE1A511393E9F60828B57B
```

Архив и распаковка хранились вне проекта. В C:\pgbouncer установлены штатные файлы программы. `pgbouncer.exe --version` показал **PgBouncer 1.26.1, libevent 2.1.13-stable, OpenSSL 3.6.5**. Основные команды установки и запуска:

```powershell
$zip = "$env:TEMP\codex-lab07\pgbouncer-1.26.1-windows-x86_64.zip"
curl.exe -fL -o $zip 'https://github.com/pgbouncer/pgbouncer/releases/download/pgbouncer_1_26_1/pgbouncer-1.26.1-windows-x86_64.zip'
Get-FileHash -LiteralPath $zip -Algorithm SHA256
Expand-Archive -LiteralPath $zip -DestinationPath "$env:TEMP\codex-lab07\pgbouncer-package"
# После проверки хэша файлы перенесены в отдельный защищённый C:\pgbouncer.
& 'C:\pgbouncer\pgbouncer.exe' --version
Start-Process 'C:\pgbouncer\pgbouncer.exe' 'C:\pgbouncer\pgbouncer.ini' -WindowStyle Hidden
```

Выбран разрешённый оригиналом **фоновый процесс**, не служба Windows. Каталог защищён ACL: текущий пользователь, SYSTEM и администраторы. После перезагрузки Windows потребуется штатно запустить процесс снова; автоматический запуск не настраивался.

Конфигурация: PostgreSQL 127.0.0.1:5432/eshop, PgBouncer 127.0.0.1:6432, transaction, max_client_conn=200, default_pool_size=10, min_pool_size=2, reserve_pool_size=5, reserve_pool_timeout=5. Добавлены extra_float_digits в ignore_startup_parameters, max_prepared_statements=200, log_connections/log_disconnections=1, административный пользователь pgbouncer_admin.

Полный безопасный пример — [pgbouncer.ini.example](pgbouncer.ini.example), архитектура — [pgbouncer_architecture.mermaid](pgbouncer_architecture.mermaid). Пример не содержит паролей и хэшей; рабочий userlist расположен отдельно.

Пример конфигурации отражает историческое состояние лабораторной №7. TLS на обоих участках подключения добавлен и проверен в [лабораторной №8](../lab08/lab_08_Епифанова.md); её настройки описывают последующее состояние пула.

### Диаграмма Mermaid

```mermaid
flowchart LR
    subgraph Clients["Клиенты — до 200 подключений"]
        App["Приложение / pgbench<br/>app_backend"]
        GUI["DBeaver<br/>eshop_PgBouncer"]
    end
    PGB["PgBouncer 1.26.1<br/>127.0.0.1:6432<br/>pool_mode = transaction"]
    Pool["Пул eshop / app_backend<br/>10 основных серверных соединений<br/>+ до 5 резервных при ожидании > 5 с"]
    PG["PostgreSQL 17.11<br/>127.0.0.1:5432<br/>база eshop, RLS включён"]
    Direct["Основное подключение DBeaver<br/>postgres"]
    Admin["psql — pgbouncer_admin<br/>виртуальная БД pgbouncer"]
    App --> PGB
    GUI --> PGB
    PGB --> Pool --> PG
    Direct --> PG
    Admin -. "SHOW POOLS / CLIENTS / SERVERS / STATS" .-> PGB
```



Рабочий userlist хранится вне проекта в защищённом каталоге: две SCRAM-записи, UTF-8 без BOM. Для app_backend использован существующий verifier, для виртуального администратора — отдельный секрет без создания роли PostgreSQL. Пароли существующих ролей не менялись; auth_type=scram-sha-256 проверен по [руководству PgBouncer](https://www.pgbouncer.org/config.html#authentication-file-format).

### 5.2. Подключение, RLS и административная консоль (3.5)

| Подключение | Роль | Видимых orders |
|---|---|---:|
| PostgreSQL :5432 | postgres | 200000 |
| PostgreSQL :5432 | app_backend | 9833 |
| PgBouncer :6432 | app_backend | 9833 |

Приложение видит pending=3922 и processing=5911. Это действие существующих политик RLS, а не потеря заказов или ошибка пула. Политики и BYPASSRLS не менялись.

В DBeaver создано отдельное подключение eshop_PgBouncer; основное eshop на 5432 сохранено. Подключение проверено в интерфейсе запросом current_user/count(*).

![Постоянное подключение PgBouncer и 9833 заказа под app_backend](screenshots/04_pgbouncer_connection.png)

Через psql к виртуальной БД pgbouncer выполнены **SHOW POOLS, SHOW CLIENTS, SHOW SERVERS, SHOW STATS**. При открытых двух клиентах transaction-опыта получен срез:

| Показатель eshop/app_backend | Значение |
|---|---:|
| cl_active | 2 |
| cl_waiting | 0 |
| sv_active | 1 |
| sv_idle | 0 |
| remote_pid активного сервера | 13992 |
| total_xact_count / total_query_count | 9 / 10 |
| total_server_assignment_count | 9 |

SHOW CLIENTS показал lab07_tx_C1 (idle) и lab07_tx_C2 (active), SHOW SERVERS — связь C2 с PID 13992. Это реальный срез до закрытия клиентов. Поля cl_active и PostgreSQL state='active' имеют разный смысл: idle-клиент PgBouncer тоже может учитываться среди обслуживаемых клиентов.

### 5.3. Нагрузочный тест (3.6)

Использован один запрос из блока bench: SELECT count(*) FROM orders WHERE status='pending'. Он скопирован во временный сценарий вне проекта. pgbench -i не выполнялся. Все тесты — под app_backend, одна база, 50 клиентов, 4 потока, 30 секунд, query mode simple. Настройки данных и индексов между тестами не менялись.

```powershell
# Учётные данные передавались дочерним процессам через окружение без вывода в консоль.
& "$pg\pgbench.exe" -h 127.0.0.1 -p 6432 -U app_backend -d eshop -n -c 50 -j 4 -T 30 -f "$env:TEMP\codex-lab07\select.sql"
& "$pg\pgbench.exe" -h 127.0.0.1 -p 5432 -U app_backend -d eshop -n -c 50 -j 4 -T 30 -f "$env:TEMP\codex-lab07\select.sql"
```

Мониторинг pg_stat_activity считал app_backend только в eshop, параллельно выполнялся SHOW POOLS. Основной transaction-тест начат после очистки собственных учебных соединений пула. Для прямого контрольного теста выполнены PAUSE eshop и проверка **0 app_backend-backends** до запуска; после теста — RESUME eshop. Чужие соединения не завершались. В таблице — максимумы периодических замеров; короткие пики между ними не измерены.

| Режим | Клиентов | Backend, максимум замеров | Транзакций | TPS | Средняя задержка, мс | Ошибок |
|---|---:|---:|---:|---:|---:|---:|
| PgBouncer transaction :6432 | 50 | 10 | 194973 | 6551,870292 | 7,631 | 0 |
| Напрямую :5432 | 50 | 50 | 223691 | 7625,718366 | 6,557 | 0 |
| PgBouncer session :6432, самостоятельный опыт | 50 | 15 | 190961 | 6422,865443 | 7,785 | 0 |

Для transaction получено 29 срезов пулов: sv_active максимум 10, резерв не понадобился, cl_waiting максимум 42 при наборе/обслуживании нагрузки. Для session — 26 срезов: после пяти секунд использованы 15 серверов; 35 клиентов ждали, при начальном наборе максимум ожидающих достигал 44. В прямом контрольном тесте получено четыре среза: до/в ходе набора/под нагрузкой/после; под нагрузкой — 50 серверов, из них 40 active в данном снимке. Детальная периодичность не была строго постоянной под высокой нагрузкой Windows.

Ключевые строки фактического вывода pgbench (повторяющиеся NOTICE сокращены):

<details><summary>Transaction :6432</summary>

```text
pgbench (17.11)
scaling factor: 1
query mode: simple
number of clients: 50
number of threads: 4
maximum number of tries: 1
duration: 30 s
number of transactions actually processed: 194973
number of failed transactions: 0 (0.000%)
latency average = 7.631 ms
initial connection time = 495.900 ms
tps = 6551.870292 (without initial connection time)
```

</details>

<details><summary>Напрямую :5432, при отсутствии оставшихся серверов пула</summary>

```text
pgbench (17.11)
scaling factor: 1
query mode: simple
number of clients: 50
number of threads: 4
maximum number of tries: 1
duration: 30 s
number of transactions actually processed: 223691
number of failed transactions: 0 (0.000%)
latency average = 6.557 ms
initial connection time = 852.132 ms
tps = 7625.718366 (without initial connection time)
```

</details>

<details><summary>Session :6432</summary>

```text
pgbench (17.11)
scaling factor: 1
query mode: simple
number of clients: 50
number of threads: 4
maximum number of tries: 1
duration: 30 s
number of transactions actually processed: 190961
number of failed transactions: 0 (0.000%)
latency average = 7.785 ms
initial connection time = 615.948 ms
tps = 6422.865443 (without initial connection time)
NOTICE:  No server connection available in postgres backend, client being queued
```

</details>

TPS через transaction ниже прямого примерно на 14,08%: для короткого локального SELECT добавляется работа прокси и очереди. При настройке **50 клиентов нагрузки измерено 10 backend-процессов**. Ошибок транзакций нет; статистика обслуживания каждого клиента не собиралась. Память не измерялась; её расчётная оценка приведена в обосновании.

**Дополнительное подтверждение работы пула под нагрузкой.** Отдельно выполнен ещё один тест на :6432: тот же запрос и роль, 50 клиентов, 4 потока, 30 секунд. Он не заменяет исходные измерения в таблице выше. Во время выполнения pgbench административная консоль SHOW POOLS показала для eshop/app_backend:

| cl_active | cl_waiting | sv_active | sv_idle | sv_used | sv_login | pool_mode |
|---:|---:|---:|---:|---:|---:|---|
| 12 | 38 | 10 | 0 | 0 | 0 | transaction |

![Реальный SHOW POOLS во время дополнительного теста с 50 клиентами](screenshots/06_load_test.png)

На снимке PowerShell видны 50 клиентских соединений (12+38) и 10 серверных; pgbench в этот момент ещё выполняется. Итог дополнительного запуска:

```text
pgbench (17.11)
query mode: simple
number of clients: 50
number of threads: 4
duration: 30 s
number of transactions actually processed: 201346
number of failed transactions: 0 (0.000%)
latency average = 7.382 ms
initial connection time = 575.620 ms
tps = 6773.441459 (without initial connection time)
```

### 5.4. Ограничения transaction mode (3.7)

Оба опыта повторно проверены независимыми psql-клиентами. PID и соответствующая команда SET, SHOW, PREPARE или EXECUTE выполняются **в одной явной транзакции**: между BEGIN и COMMIT/ROLLBACK backend не меняется. Второй клиент удерживал сервер, на котором первый выполнил PREPARE, чтобы EXECUTE получил другой backend.

```text
C1 initial:        16392 | 4MB
C1 SET + SHOW:     16392 | 64MB
C2 PID + SHOW:     16392 | 64MB
C1 PREPARE + PID:  16392; q | {integer}
C2 BEGIN holds:    16392
C1 PID + EXECUTE:  13368
ERROR:  26000: prepared statement "q" does not exist
C1: ROLLBACK
C1 cleanup:        16392 | 4MB
C2 cleanup:        16392 | 4MB
```

SET изменил серверную сессию, которая досталась другому клиенту. Запрос q существовал у PID 16392 и отсутствовал у 13368. После ошибки внутри транзакции выполнен **ROLLBACK**, удерживающая транзакция C2 завершена COMMIT. Затем выполнены RESET ALL и DEALLOCATE ALL, клиенты закрыты, собственный пул перезапущен для очистки сессионного состояния.

SQL PREPARE/EXECUTE отличается от подготовленных запросов протокола JDBC: последние поддерживаются современным PgBouncer при max_prepared_statements>0. Для временного work_mem подходит SET LOCAL в транзакции. LISTEN, сессионные advisory locks и временные объекты между транзакциями требуют другого режима/подхода; отправка NOTIFY сама по себе допустима.

## 6. Часть 4. Обоснование PgBouncer

Заполнен [pgbouncer_justification.md](pgbouncer_justification.md) по оригинальному шаблону: проблема и исходное состояние, конфигурация, объяснение параметров, измеренный эффект, ограничения, вывод. Пул 20 из шаблона заменён фактически настроенными 10+5 согласно практической части. Предполагаемая память обозначена расчётом, а не измеренной экономией. Документ не дублирует планы и все детали экспериментов.

## 7. Самостоятельная работа

### 7.1. LOWER(name) для products

До функционального индекса оригинальный запрос LOWER(name)='товар 42' выполнил Seq Scan: 10 страниц, 0 строк, 0,289 мс. Создан **idx_products_name_lower** (48 КиБ). После него запрос выбрал Bitmap Heap/Index Scan: 2 страницы, 0 строк, 0,390 мс. Обязательный опыт enable_seqscan=off также использовал этот индекс, 0,430 мс; затем выполнен RESET, SHOW enable_seqscan вернул **on**.

Нулевой результат объяснён проверкой datcollate/datctype: обе локали **C**. В этой базе LOWER('Товар 42') возвращает **'Товар 42'**, поэтому исходное имя не равно литералу 'товар 42'. Индекс применим, но не изменяет правила преобразования регистра. Локаль и исходные строки не менялись.

Дополнительный положительный контроль LOWER(name)=LOWER('Товар 42') нашёл **1 строку**, использовал **Index Scan idx_products_name_lower**, hit=3, Execution Time **0,083 мс**. Обычный индекс по исходному name не хранит значения выражения LOWER(name) и не заменяет индекс по этому выражению. На маленькой таблице индекс не обязан выигрывать по времени; сравниваются также алгоритм и число страниц.

<details><summary>Планы исходного самостоятельного запроса и положительного контроля</summary>

```text
Seq Scan on products  (cost=0.00..25.00 rows=5 width=72) (actual time=0.236..0.237 rows=0 loops=1)
  Filter: (lower(name) = 'товар 42'::text)
  Rows Removed by Filter: 1000
  Buffers: shared hit=10
Planning:
  Buffers: shared hit=75
Planning Time: 2.177 ms
Execution Time: 0.289 ms
```

```text
Bitmap Heap Scan on products  (cost=4.31..12.80 rows=5 width=72) (actual time=0.096..0.097 rows=0 loops=1)
  Recheck Cond: (lower(name) = 'товар 42'::text)
  Buffers: shared hit=2
  ->  Bitmap Index Scan on idx_products_name_lower  (cost=0.00..4.31 rows=5 width=0) (actual time=0.069..0.069 rows=0 loops=1)
        Index Cond: (lower(name) = 'товар 42'::text)
        Buffers: shared hit=2
Planning:
  Buffers: shared hit=95
Planning Time: 7.557 ms
Execution Time: 0.390 ms
```

```text
SET
Bitmap Heap Scan on products  (cost=4.31..12.80 rows=5 width=72) (actual time=0.105..0.106 rows=0 loops=1)
  Recheck Cond: (lower(name) = 'товар 42'::text)
  Buffers: shared hit=2
  ->  Bitmap Index Scan on idx_products_name_lower  (cost=0.00..4.31 rows=5 width=0) (actual time=0.079..0.079 rows=0 loops=1)
        Index Cond: (lower(name) = 'товар 42'::text)
        Buffers: shared hit=2
Planning:
  Buffers: shared hit=95
Planning Time: 6.909 ms
Execution Time: 0.430 ms
RESET
on
```

```text
C|C
42|Товар 42|Товар 42|Товар 42
Index Scan using idx_products_name_lower on products  (cost=0.28..8.29 rows=1 width=72) (actual time=0.037..0.037 rows=1 loops=1)
  Index Cond: (lower(name) = 'Товар 42'::text)
  Buffers: shared hit=3
Planning:
  Buffers: shared hit=26
Planning Time: 0.231 ms
Execution Time: 0.083 ms
```

</details>

![Дополнительный положительный контроль функционального индекса](screenshots/05_functional_index.png)

На кадре — отдельный реальный запуск, 0,095 мс; третий запуск измерений выше сохранён отдельно.

### 7.2. Session mode

В конфигурации собственного PgBouncer выставлен pool_mode=session, процесс штатно перезапущен. Базовые параметры 10+5 сохранены. Повторены оба опыта:

```text
C1 initial:        1684 | 4MB
C1 SET + SHOW:     1684 | 64MB
C2 PID + SHOW:     7940 | 4MB
C1 PREPARE + PID:  1684; q | {integer}
C2 BEGIN holds:    7940
C1 PID + EXECUTE:  1684
C1: COMMIT
pg_prepared_statements: q | {integer}
stderr C1: empty
stderr C2: empty
C1 cleanup:        1684 | 4MB
C2 cleanup:        7940 | 4MB
```

В повторной проверке PID и каждая проверяемая команда также объединены явной транзакцией. Backend закреплён за клиентом: SET не перешёл C2, q сохранился у C1 и EXECUTE выполнился без ошибки. Для id=1 строки приложению не видны из-за RLS; отсутствие строк не означает ошибку EXECUTE.

В исходном session-тесте (раздел 5.3) при 50 клиентах использовалось не более 15 серверов; остальные сеансы ожидали освобождения backend, очередь достигала 44 клиентов при наборе пула и 35 после подключения резерва. Тест завершился штатно, ошибок транзакций не зарегистрировано. Это **не подтверждает**, что все 50 клиентов успели выполнить запросы или обслуживались равномерно: индивидуальная статистика клиентов и задержка очереди не измерялись.

После опыта настройки клиентов сброшены, подготовленные запросы удалены, все учебные клиенты закрыты. Возвращён **transaction mode**, процесс снова запущен, подключение и 9833 заказа через пул проверены. Постоянные work_mem и enable_seqscan не изменены.

### 7.3. Сравнение режимов

Сверено с [документацией установленной версии 1.26.1](https://www.pgbouncer.org/features.html) и [настройками пула](https://www.pgbouncer.org/config.html).

| Режим | Возврат backend | Возможности и ограничения | Когда применять |
|---|---|---|---|
| session | После отключения клиента | Сессионные SET, SQL PREPARE, LISTEN, временные таблицы и сессионные advisory locks сохраняют обычную семантику | Приложения с сессионным состоянием, административные задачи |
| transaction | После COMMIT/ROLLBACK, включая неявную транзакцию одного запроса | SET LOCAL внутри транзакции; подготовленные запросы протокола при max_prepared_statements>0. Сессионный SET/SQL PREPARE ненадёжен; LISTEN и объекты между транзакциями не подходят. NOTIFY разрешён, временные таблицы — с подходящим сроком жизни, например ON COMMIT DROP | Короткие независимые транзакции веб-приложений |
| statement | После отдельного оператора | Не поддерживает многооператорные явные транзакции; ограничения сессионного состояния аналогичны transaction | Специализированные операции в autocommit, когда транзакции из нескольких команд не нужны |

Режим statement описан по документации; отдельный практический тест не требовался и не заявляется выполненным.

## 8. Итоговое состояние и вывод

| Таблица | Строк |
|---|---:|
| customers | 20000 |
| products | 1000 |
| orders | 200000 |
| order_items | 600000 |
| audit_log | 0 |
| price_history | 0 |

Сохранены новое распределение статусов и предусмотренные изменения created_at. Отпечатки всех данных после перераспределения, кроме намеренно изменяемого created_at заказов, совпали при итоговом контроле. Роли и членство совпали с исходными; сравнение схемы показало только пять новых индексов и reloptions orders. Владельцы, ACL, 6 политик RLS и 15 валидных ограничений сохранены; RLS включён у customers и orders. Отсутствующих родителей заказов/позиций — 0.

Индексов **16**, все indisvalid/indisready=true: 11 исходных и пять новых — idx_orders_active, idx_orders_status_created, idx_order_items_product, idx_customers_email_lower, idx_products_name_lower. Полный учебный idx_orders_status удалён; обратный временный индекс не создавался. Последовательности соответствуют большим наборам: 20000/1000/200000/600000, is_called=true; у пустых audit_log/price_history — 1, false.

pg_stat_statements сохранён. Итоговые параметры: work_mem=4096kB, enable_seqscan=on, log_min_duration_statement=500ms, log_lock_waits=on, logging_collector=on, исходные log_line_prefix и lc_messages=C. WAL: replica, archive_mode=on, архивная команда не менялась. Контрольный счётчик архивации — **90**, failed_count=0, последний WAL **00000001000000000000005E**, last_archived_time **2026-12-06 22:32:02.074275+03**. Экспериментальных открытых транзакций и ожиданий Lock нет.

PgBouncer работает на **127.0.0.1:6432 в transaction mode**, основной PostgreSQL — на 5432. Настройки autovacuum orders сохранены. Оба подключения DBeaver доступны. Проверены предварительные условия ЛР8 — существующая ролевая модель; сама ЛР8 не начиналась.

![Итоговый кадр: основное подключение, шесть таблиц и количества под postgres](screenshots/07_final_eshop_state.png)

**Вывод.** Селективные индексы сократили лишнее чтение; составной индекс позволил сразу найти нужный диапазон. Снижение порога autovacuum подтверждено автоматическим запуском до ручной очистки. PgBouncer уменьшил число серверных процессов при 50 клиентах, но не увеличил TPS короткого локального SELECT. Session и transaction проверены на настоящих независимых соединениях. Существенная особенность стенда — регистр кириллицы при локали C; она объяснена и проверена положительным контролем без изменения принятых данных.

## 9. Оригинальный чек-лист преподавателя

- [x] Статусы перераспределены, числа совпали с эталоном 0.2, VACUUM ANALYZE orders выполнен.
- [x] idx_orders_active создан; размер сравнен с полным; план pending показывает Bitmap Index Scan по нему.
- [x] idx_orders_status_created создан; планы и Buffers сравнены; порядок столбцов объяснён.
- [x] idx_order_items_product создан CONCURRENTLY, indisvalid=true; планы до/после сравнены.
- [x] Показано применение idx_customers_email_lower для LOWER(email) и обычного индекса без LOWER.
- [x] autovacuum_vacuum_scale_factor=0.01; фактически подтверждён рост autovacuum_count после превышения порога.
- [x] PgBouncer работает на 6432; SELECT count(*) выполнен через него с учётом RLS.
- [x] SHOW POOLS показал eshop с cl_active>0 при открытых клиентах.
- [x] Таблица нагрузки заполнена; измеренный backend count через transaction-пул — 10, не более 15.
- [x] pgbouncer_justification.md заполнен собственными измерениями.

Дополнительно выполнены все три самостоятельных задания. 
