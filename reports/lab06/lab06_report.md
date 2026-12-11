# Отчёт по анализу запросов eshop

**Группа:** ПИ 4-2  
**Студент:** Епифанова Татьяна   
**Среда:** PostgreSQL 17.11, Windows 10, localhost:5432/eshop, postgres.

## Подготовка и методика

Ход работы, страховочная копия, команды PowerShell, скриншоты и чек-лист — в [основном отчёте](lab_06_Епифанова.md). Здесь собраны числовые результаты, объяснения и реальные планы. SQL распределён по [подготовке](sql/01_prepare_data.sql), [нагрузке](sql/02_pg_stat_statements.sql), [EXPLAIN и индексам](sql/03_explain_indexes.sql), [оптимизации](sql/04_query_optimization.sql).

Выполнен оригинальный генератор с setseed(0.42), generate_series и ANALYZE. Числа ниже получены в этой базе, а не перенесены из эталона.

| Таблица | Строк | Страниц heap до опытов | Размер heap, байт |
|---|---:|---:|---:|
| customers | 20000 | 217 | 1777664 |
| products | 1000 | 10 | 81920 |
| orders | 200000 | 1788 | 14647296 |
| order_items | 600000 | 5000 | 40960000 |
| audit_log | 0 | 0 | 0 |
| price_history | 0 | 0 | 0 |

Размер страницы — 8192 байта, shared_buffers — 128MB. Размеры heap не включают индексы. После UPDATE с откатом физический размер может увеличиться, хотя видимые данные не меняются; исходные размеры используются только для анализа исходной нагрузки.

| Регион | Клиентов | Доля, % | Статус | Заказов | Доля, % |
|---|---:|---:|---|---:|---:|
| EKB | 4645 | 23,23 | cancelled | 40209 | 20,10 |
| KZN | 4805 | 24,03 | delivered | 40227 | 20,11 |
| MSK | 1007 | 5,04 | pending | 39978 | 19,99 |
| NSK | 4736 | 23,68 | processing | 39803 | 19,90 |
| SPB | 4807 | 24,04 | shipped | 39783 | 19,89 |

Заказы созданы в диапазоне **2024-12-04 17:38:54.045842+03 — 2026-12-04 17:22:29.477995+03**. При первом замере последних 30 дней — 8124, старше 700 дней — 8237. На каждый из 200000 заказов приходится ровно 3 позиции. Граница `now()` меняется со временем: в позднем сравнении двух JOIN отобрано 8110 недавних заказов и 411 заказов MSK. Это изменение границы периода, а не потеря строк.

Нагрузка Q1–Q3 выполнена по **пять раз**, с полным получением результата. Статистика сбрасывается только для postgres в eshop, затем отбираются именно формы Q1–Q3. План EXPLAIN и служебные команды в эту таблицу не входят. При сравнении планов каждый вариант выполнен **три раза**, используется **третий**, включая неудачный по времени запуск. Отдельные серии pg_stat_statements и EXPLAIN не смешиваются: первая включает работу по выдаче результата, вторая — накладные расходы измерения узлов.

## 1. pg_stat_statements

### 1.1. Статус подключения

До изменения shared_preload_libraries был пуст. После сохранения конфигурации, добавления библиотеки и перезапуска создано расширение **pg_stat_statements 1.11**. `SELECT count(*) FROM pg_stat_statements` сразу после подключения вернул **2**, при итоговом SQL-контроле — **48**, без ошибок. Число записей увеличивается от последующих запросов и не является числом пользовательских шаблонов.

### 1.2. Топ-10 запросов до индексации

Подходящих пользовательских форм только три. Q1 — клиенты, COUNT заказов и SUM выручки; Q2 — pending по created_at; Q3 — продажи по товарам. Полные исходные запросы сохранены в SQL, нормализованный status в статистике представлен как `$1`.

| query_preview | calls | total_ms | mean_ms | stddev_ms | shared_blks_hit | shared_blks_read | страниц/calls |
|---|---:|---:|---:|---:|---:|---:|---:|
| Q1: SELECT c.name, COUNT(o.id), SUM(o.total_amount)… | 5 | 1232,577 | 246,515 | 29,241 | 10040 | 0 | 2008,00 |
| Q3: SELECT p.name, SUM(oi.quantity)… | 5 | 738,534 | 147,707 | 29,345 | 25247 | 0 | 5049,40 |
| Q2: SELECT * FROM orders WHERE status = $1… | 5 | 498,181 | 99,636 | 46,897 | 8955 | 0 | 1791,00 |

`mean=total/calls`; `stddev` — стандартное отклонение длительности вызовов. Страницы/calls = (hit+read)/calls. Hit — обращение к странице в shared_buffers; read — загрузка страницы вне shared_buffers, возможно из кэша ОС. Это обращения, а не число уникальных страниц, поэтому нельзя складывать Buffers всех вложенных узлов: родитель уже включает дочерние.

### 1.3. Запросы, читающие всю таблицу (Q1–Q3)

| Запрос | Читает всю таблицу? | Обоснование |
|---|---|---|
| Q1 | Да, orders и customers | 2008 страниц/вызов близки к 1788+217=2005. План подтверждает Seq Scan обеих таблиц; нужны все клиенты и все заказы |
| Q2 | Да, orders | 1791 близко к 1788. Из 200000 строк прочитаны все, возвращены 39978, отфильтрованы 160022 |
| Q3 | Да, order_items и products | 5049,4 близко к 5000 страниц позиций и маленькой products. План: Parallel Seq Scan 200000×3=600000 позиций; products читается каждым участником |

Небольшое превышение сумм размеров объясняется дополнительными обращениями и параллельными участниками. Все read=0: в данной серии таблицы уже находились в кэше. Вывод о полном чтении основан на сумме hit+read и подтверждён планами.

## 2. EXPLAIN ANALYZE: до и после создания индексов

### 2.1. Базовый запрос и чтение плана

Базовый пример части 2.1 (клиенты и COUNT без суммы/сортировки) дал 20000 групп, Execution Time **241,676 мс**, Hash Right Join и HashAggregate. У него нет spill: Batches=1, память 2833kB. Это отдельный запрос, его время не подменяет Q1.

```text
HashAggregate  (cost=5980.11..6180.11 rows=20000 width=34) (actual time=233.651..239.426 rows=20000 loops=1)
  Group Key: c.id
  Batches: 1  Memory Usage: 2833kB
  Buffers: shared hit=2005
  ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=34) (actual time=7.860..142.197 rows=200002 loops=1)
        Hash Cond: (o.customer_id = c.id)
        Buffers: shared hit=2005
        ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=16) (actual time=0.062..22.974 rows=200000 loops=1)
              Buffers: shared hit=1788
        ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=7.671..7.673 rows=20000 loops=1)
              Buckets: 32768  Batches: 1  Memory Usage: 1506kB
              Buffers: shared hit=217
              ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.026..3.307 rows=20000 loops=1)
                    Buffers: shared hit=217
Planning:
  Buffers: shared hit=141
Planning Time: 6.245 ms
Execution Time: 241.676 ms
```

Практические примеры узлов:

- **Seq Scan:** Q2 читает orders целиком и проверяет status.
- **Parallel Seq Scan:** Q3 читает order_items тремя участниками. Actual rows показаны в среднем на цикл; 200000×3 означает 600000 строк.
- **Hash Join:** строит хеш меньшего входа, затем ищет совпадения другого. Batches относится к конкретному Hash; HashAggregate тоже может разбиваться на партии, но это отдельный узел.
- **Nested Loop:** после индексации для 411 заказов выполняется поиск позиций; `rows=3 loops=411` означает 1233 строки.
- **Bitmap Index + Bitmap Heap Scan:** индекс собирает адреса подходящих строк, таблица читается по отмеченным страницам. Для недавних заказов прочитано 1768 heap-страниц.
- **Index Scan:** idx_order_items_order сразу находит позиции по order_id.

Оценки нужно сравнивать с фактом в одном масштабе: после индексации для Bitmap orders estimated=8121, actual=8110, loops=1; для Index Scan позиций estimated=3, actual=3 на цикл. До индексации Parallel Seq Scan имеет оценки на параллельный план, поэтому нельзя сравнивать их с полным размером таблицы без учёта циклов и рабочих процессов. Planning Time и Execution Time указаны отдельно в каждом плане; cost — условная стоимость, а не миллисекунды.

### 2.2. Запрос с MSK, датой и двумя JOIN (части 2.3–2.4)

Точный запрос преподавателя сохранён в блоке `join`. До и после четырёх индексов запрос выполнен в одной транзакции с фиксированным значением now(). Одинаковая граница дат и неизменные данные обеспечили по 411 строк результата. Создание индексов завершено COMMIT.

| Вариант | 1-й запуск, мс | 2-й, мс | **3-й, мс** |
|---|---:|---:|---:|
| До четырёх индексов | 235,489 | 198,637 | **195,840** |
| После четырёх индексов | 14,768 | 10,699 | **17,471** |

| Метрика преподавателя | До индексов | После индексов |
|---|---|---|
| Сканирование orders | Parallel Seq Scan | Bitmap Heap Scan + Bitmap Index Scan idx_orders_created_at |
| Сканирование order_items | Parallel Seq Scan | Index Scan idx_order_items_order |
| JOIN | Hash Join, Parallel Hash Join | Hash Join, Nested Loop |
| Execution Time, мс | 195,840 | 17,471 |
| shared hit + read | 7553 + 0 = 7553 | 4477 + 0 = 4477 |
| Planning Time, мс | 0,504 | 0,626 |

Индексы region и created_at помогают отбору, индекс order_id — поиску трёх позиций заказа. Индекс customer_id создан по заданию, но в этом фактическом плане не выбран. Его наличие не означает обязательное использование. Ускорение третьего запуска — 11,21 раза, обращения к shared-страницам уменьшились примерно на 40,73%.

**До индексов:**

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

**После индексов:**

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

### 2.3. Сравнение Q1–Q3 по шаблону

| Запрос | Node type до | Время до, мс | Node type после | Время после, мс | Buffers до | Buffers после |
|---|---|---:|---|---:|---:|---:|
| Q1 | Seq Scan → Hash Right Join → HashAggregate | 427,963 | Те же узлы | 338,092 | hit 2008, read 0 | hit 2008, read 0 |
| Q2 | Seq Scan → Sort | 66,590 | Те же узлы | 43,520 | hit 1791, read 0 | hit 1791, read 0 |
| Q3 | Parallel Seq Scan → Hash Join → агрегация | 165,798 | Те же узлы | 143,544 | hit 5052, read 0 | hit 5052, read 0 |

Четыре индекса не изменили алгоритмы этих трёх запросов. Q1/Q3 нужны все строки, Q2 фильтрует status, который не покрыт четырьмя индексами. Различия времени отражают вариацию запусков и состояние среды; считать их доказанным эффектом индексов нельзя.

<details>
<summary>Q1: полный план до индексов</summary>

```text
Sort  (cost=8158.88..8208.88 rows=20000 width=66) (actual time=408.364..412.223 rows=20000 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: quicksort  Memory: 2172kB
  Buffers: shared hit=2008, temp read=179 written=341
  ->  HashAggregate  (cost=6480.11..6730.11 rows=20000 width=66) (actual time=371.861..396.621 rows=20000 loops=1)
        Group Key: c.id
        Batches: 5  Memory Usage: 8241kB  Disk Usage: 1688kB
        Buffers: shared hit=2005, temp read=179 written=341
        ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=40) (actual time=8.319..197.786 rows=200002 loops=1)
              Hash Cond: (o.customer_id = c.id)
              Buffers: shared hit=2005
              ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.036..31.190 rows=200000 loops=1)
                    Buffers: shared hit=1788
              ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=8.145..8.148 rows=20000 loops=1)
                    Buckets: 32768  Batches: 1  Memory Usage: 1506kB
                    Buffers: shared hit=217
                    ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.049..3.416 rows=20000 loops=1)
                          Buffers: shared hit=217
Planning:
  Buffers: shared hit=163
Planning Time: 6.202 ms
Execution Time: 427.963 ms
```

</details>

<details>
<summary>Q1: полный план после индексов</summary>

```text
Sort  (cost=8158.88..8208.88 rows=20000 width=66) (actual time=300.263..306.486 rows=20000 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: quicksort  Memory: 2172kB
  Buffers: shared hit=2008, temp read=179 written=341
  ->  HashAggregate  (cost=6480.11..6730.11 rows=20000 width=66) (actual time=236.255..277.785 rows=20000 loops=1)
        Group Key: c.id
        Batches: 5  Memory Usage: 8241kB  Disk Usage: 1688kB
        Buffers: shared hit=2005, temp read=179 written=341
        ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=40) (actual time=4.311..121.661 rows=200002 loops=1)
              Hash Cond: (o.customer_id = c.id)
              Buffers: shared hit=2005
              ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.025..17.285 rows=200000 loops=1)
                    Buffers: shared hit=1788
              ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=4.216..4.221 rows=20000 loops=1)
                    Buckets: 32768  Batches: 1  Memory Usage: 1506kB
                    Buffers: shared hit=217
                    ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.017..1.976 rows=20000 loops=1)
                          Buffers: shared hit=217
Planning:
  Buffers: shared hit=219
Planning Time: 9.982 ms
Execution Time: 338.092 ms
```

</details>

<details>
<summary>Q2: полный план до индексов</summary>

```text
Sort  (cost=7285.94..7384.16 rows=39287 width=39) (actual time=57.407..64.177 rows=39978 loops=1)
  Sort Key: created_at
  Sort Method: quicksort  Memory: 3416kB
  Buffers: shared hit=1791
  ->  Seq Scan on orders  (cost=0.00..4288.00 rows=39287 width=39) (actual time=0.039..41.018 rows=39978 loops=1)
        Filter: (status = 'pending'::text)
        Rows Removed by Filter: 160022
        Buffers: shared hit=1788
Planning:
  Buffers: shared hit=92
Planning Time: 3.644 ms
Execution Time: 66.590 ms
```

</details>

<details>
<summary>Q2: полный план после четырёх индексов</summary>

```text
Sort  (cost=7285.94..7384.16 rows=39287 width=39) (actual time=38.338..42.042 rows=39978 loops=1)
  Sort Key: created_at
  Sort Method: quicksort  Memory: 3416kB
  Buffers: shared hit=1791
  ->  Seq Scan on orders  (cost=0.00..4288.00 rows=39287 width=39) (actual time=0.021..28.251 rows=39978 loops=1)
        Filter: (status = 'pending'::text)
        Rows Removed by Filter: 160022
        Buffers: shared hit=1788
Planning:
  Buffers: shared hit=121
Planning Time: 4.874 ms
Execution Time: 43.520 ms
```

</details>

<details>
<summary>Q3: полный план до индексов</summary>

```text
Sort  (cost=10804.56..10807.06 rows=1000 width=30) (actual time=161.040..165.500 rows=1000 loops=1)
  Sort Key: (sum(oi.quantity)) DESC
  Sort Method: quicksort  Memory: 71kB
  Buffers: shared hit=5052
  ->  Finalize GroupAggregate  (cost=10501.38..10754.73 rows=1000 width=30) (actual time=159.645..165.021 rows=1000 loops=1)
        Group Key: p.id
        Buffers: shared hit=5052
        ->  Gather Merge  (cost=10501.38..10734.73 rows=2000 width=30) (actual time=159.637..164.515 rows=3000 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=5052
              ->  Sort  (cost=9501.36..9503.86 rows=1000 width=30) (actual time=100.704..100.769 rows=1000 loops=3)
                    Sort Key: p.id
                    Sort Method: quicksort  Memory: 71kB
                    Buffers: shared hit=5052
                    Worker 0:  Sort Method: quicksort  Memory: 71kB
                    Worker 1:  Sort Method: quicksort  Memory: 71kB
                    ->  Partial HashAggregate  (cost=9441.53..9451.53 rows=1000 width=30) (actual time=100.241..100.432 rows=1000 loops=3)
                          Group Key: p.id
                          Batches: 1  Memory Usage: 193kB
                          Buffers: shared hit=5036
                          Worker 0:  Batches: 1  Memory Usage: 193kB
                          Worker 1:  Batches: 1  Memory Usage: 193kB
                          ->  Hash Join  (cost=32.50..8191.53 rows=250000 width=26) (actual time=1.093..66.258 rows=200000 loops=3)
                                Hash Cond: (oi.product_id = p.id)
                                Buffers: shared hit=5036
                                ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=12) (actual time=0.013..14.533 rows=200000 loops=3)
                                      Buffers: shared hit=5000
                                ->  Hash  (cost=20.00..20.00 rows=1000 width=22) (actual time=1.056..1.057 rows=1000 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 63kB
                                      Buffers: shared hit=30
                                      ->  Seq Scan on products p  (cost=0.00..20.00 rows=1000 width=22) (actual time=0.707..0.870 rows=1000 loops=3)
                                            Buffers: shared hit=30
Planning:
  Buffers: shared hit=124
Planning Time: 4.005 ms
Execution Time: 165.798 ms
```

</details>

<details>
<summary>Q3: полный план после индексов</summary>

```text
Sort  (cost=10804.56..10807.06 rows=1000 width=30) (actual time=139.134..143.249 rows=1000 loops=1)
  Sort Key: (sum(oi.quantity)) DESC
  Sort Method: quicksort  Memory: 71kB
  Buffers: shared hit=5052
  ->  Finalize GroupAggregate  (cost=10501.38..10754.73 rows=1000 width=30) (actual time=137.921..142.854 rows=1000 loops=1)
        Group Key: p.id
        Buffers: shared hit=5052
        ->  Gather Merge  (cost=10501.38..10734.73 rows=2000 width=30) (actual time=137.907..142.402 rows=3000 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=5052
              ->  Sort  (cost=9501.36..9503.86 rows=1000 width=30) (actual time=107.854..107.901 rows=1000 loops=3)
                    Sort Key: p.id
                    Sort Method: quicksort  Memory: 71kB
                    Buffers: shared hit=5052
                    Worker 0:  Sort Method: quicksort  Memory: 71kB
                    Worker 1:  Sort Method: quicksort  Memory: 71kB
                    ->  Partial HashAggregate  (cost=9441.53..9451.53 rows=1000 width=30) (actual time=107.544..107.651 rows=1000 loops=3)
                          Group Key: p.id
                          Batches: 1  Memory Usage: 193kB
                          Buffers: shared hit=5036
                          Worker 0:  Batches: 1  Memory Usage: 193kB
                          Worker 1:  Batches: 1  Memory Usage: 193kB
                          ->  Hash Join  (cost=32.50..8191.53 rows=250000 width=26) (actual time=1.064..69.323 rows=200000 loops=3)
                                Hash Cond: (oi.product_id = p.id)
                                Buffers: shared hit=5036
                                ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=12) (actual time=0.015..15.462 rows=200000 loops=3)
                                      Buffers: shared hit=5000
                                ->  Hash  (cost=20.00..20.00 rows=1000 width=22) (actual time=1.026..1.027 rows=1000 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 63kB
                                      Buffers: shared hit=30
                                      ->  Seq Scan on products p  (cost=0.00..20.00 rows=1000 width=22) (actual time=0.676..0.828 rows=1000 loops=3)
                                            Buffers: shared hit=30
Planning:
  Buffers: shared hit=136
Planning Time: 6.106 ms
Execution Time: 143.544 ms
```

</details>

### 2.4. Безопасный EXPLAIN UPDATE

После сравнений SELECT выполнен оригинальный UPDATE статуса заказов старше 700 дней внутри BEGIN/ROLLBACK. Bitmap Scan нашёл **8240** строк; Execution Time **477,062 мс**. Откат сохранил статусы: cancelled осталось **40209**. Полные отпечатки всех шести таблиц совпали с состоянием после наполнения. Больше строк, чем при первом замере older_700_days, объясняется движущейся границей now().

```text
BEGIN
Update on orders  (cost=157.00..2090.81 rows=0 width=0) (actual time=476.757..476.758 rows=0 loops=1)
  Buffers: shared hit=110799 read=249 dirtied=2674 written=100
  ->  Bitmap Heap Scan on orders  (cost=157.00..2090.81 rows=8332 width=38) (actual time=0.925..15.603 rows=8240 loops=1)
        Recheck Cond: (created_at < (now() - '700 days'::interval))
        Heap Blocks: exact=1772
        Buffers: shared hit=1773 read=24
        ->  Bitmap Index Scan on idx_orders_created_at  (cost=0.00..154.91 rows=8332 width=0) (actual time=0.758..0.758 rows=8240 loops=1)
              Index Cond: (created_at < (now() - '700 days'::interval))
              Buffers: shared hit=1 read=24
Planning:
  Buffers: shared hit=91
Planning Time: 2.590 ms
Execution Time: 477.062 ms
ROLLBACK
```

### 2.5. auto_explain и опциональный pgBadger

В отдельном сеансе загружен auto_explain, включены log_min_duration=0, log_analyze и log_buffers. Это сеансовые настройки; после закрытия соединения они не действуют. Фрагмент настоящего серверного журнала `C:\PostgreSQL_data\log\postgresql-2026-12-04.log`:

```text
2026-12-04 18:07:37 MSK [10224]: [1-1] user=postgres,db=eshop,app=psql,client=::1 LOG:  duration: 139.431 ms  plan:
    Query Text: SELECT count(*) FROM order_items;
```

```text
LOAD
SET
SET
SET
SET
LOG:  duration: 139.431 ms  plan:
Query Text: SELECT count(*) FROM order_items;
Finalize Aggregate  (cost=9125.22..9125.23 rows=1 width=8) (actual time=135.097..139.414 rows=1 loops=1)
  Buffers: shared hit=5000
  ->  Gather  (cost=9125.00..9125.21 rows=2 width=8) (actual time=55.108..139.398 rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=5000
        ->  Partial Aggregate  (cost=8125.00..8125.01 rows=1 width=8) (actual time=22.206..22.207 rows=1 loops=3)
              Buffers: shared hit=5000
              ->  Parallel Seq Scan on order_items  (cost=0.00..7500.00 rows=250000 width=0) (actual time=0.021..13.442 rows=200000 loops=3)
                    Buffers: shared hit=5000
 count  
--------
 600000
(1 row)
```

Результат — 600000, запущены два параллельных worker. Время auto_explain включает измерение узлов, поэтому не используется как замена времени другого запроса. pgBadger/Perl не обнаружены в доступной среде; установка и HTML-отчёт не выполнялись, поскольку часть опциональная. Серверный порог медленных запросов оставлен **500ms**, формат префикса, log_lock_waits=on и lc_messages=C сохранены из ЛР5.

## 3. Анализ проблемного запроса

После четырёх индексов выполнен отдельный ограниченный сброс и по пять новых полных запусков Q1–Q3:

| Запрос | calls | total_ms | mean_ms | stddev_ms | hit | read | страниц/calls |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Q1** | 5 | 1759,228 | **351,846** | 25,651 | 10040 | 0 | 2008,00 |
| Q3 | 5 | 724,855 | 144,971 | 33,034 | 25247 | 0 | 5049,40 |
| Q2 | 5 | 553,016 | 110,603 | 11,971 | 8955 | 0 | 1791,00 |

**Выбран Q1**, а не пример Q3 из задания. Исходный SQL — блок q1 файла 02. Причина: сначала соединяются 200000 заказов с клиентами (200002 строки с учётом двух клиентов без заказов), затем выполняются группировка и сортировка. HashAggregate имеет Batches=5, Disk Usage=1688kB. Четыре индекса не устраняют необходимость полной агрегации.

**Решение:** агрегировать orders по customer_id до LEFT JOIN. Реализованный запрос — блок optimized файла 04; он возвращает COUNT=0 и revenue=NULL для клиентов без заказов. В JOIN поступает около 20000 строк. Группировка по id в оригинале сохраняет отдельных клиентов с одинаковыми именами; переписанный запрос тоже возвращает каждого клиента отдельной строкой. Порядок при равных revenue не определён ни в одном варианте.

| Запрос | Причина медленной работы | Решение | Эффект |
|---|---|---|---|
| Q1: заказы и выручка по клиентам | Большой JOIN до агрегации; HashAggregate сбрасывает часть данных на диск | Предварительная агрегация orders, затем LEFT JOIN customers | JOIN 200002 → 20000 строк; среднее пяти запусков −45,58%; временные блоки 179/341 → 43/109 |

**Планы:** по три запуска каждого варианта, исходный 382,981 / 415,844 / **373,639** мс; оптимизированный 265,454 / 273,983 / **352,278** мс. Последний оптимизированный запуск был медленнее предыдущих; он сохранён согласно методике.

| Метрика третьего EXPLAIN | До | После |
|---|---:|---:|
| Execution Time, мс | 373,639 | 352,278 |
| Planning Time, мс | 12,170 | 20,445 |
| Buffers shared hit / read | 2008 / 0 | 2008 / 0 |
| Temp read / written | 179 / 341 | 43 / 109 |
| Строк результата | 20000 | 20000 |
| HashAggregate Batches | 5 | 5 |
| HashAggregate Disk Usage, kB | 1688 | 656 |

Число партий не уменьшилось, но уменьшились ширина обрабатываемых строк, объём временных файлов и работа JOIN. work_mem не повышался; это оптимизация текста запроса, а не глобальная настройка памяти.

**Исходный Q1:**

```text
Sort  (cost=8158.88..8208.88 rows=20000 width=66) (actual time=352.474..355.437 rows=20000 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: quicksort  Memory: 2172kB
  Buffers: shared hit=2008, temp read=179 written=341
  ->  HashAggregate  (cost=6480.11..6730.11 rows=20000 width=66) (actual time=311.626..339.490 rows=20000 loops=1)
        Group Key: c.id
        Batches: 5  Memory Usage: 8241kB  Disk Usage: 1688kB
        Buffers: shared hit=2005, temp read=179 written=341
        ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=40) (actual time=7.344..165.283 rows=200002 loops=1)
              Hash Cond: (o.customer_id = c.id)
              Buffers: shared hit=2005
              ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.026..24.018 rows=200000 loops=1)
                    Buffers: shared hit=1788
              ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=7.217..7.219 rows=20000 loops=1)
                    Buckets: 32768  Batches: 1  Memory Usage: 1506kB
                    Buffers: shared hit=217
                    ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.023..3.244 rows=20000 loops=1)
                          Buffers: shared hit=217
Planning:
  Buffers: shared hit=219
Planning Time: 12.170 ms
Execution Time: 373.639 ms
```

**Оптимизированный Q1:**

```text
Sort  (cost=7857.44..7907.44 rows=20000 width=58) (actual time=333.231..337.150 rows=20000 loops=1)
  Sort Key: s.revenue DESC NULLS LAST
  Sort Method: quicksort  Memory: 2016kB
  Buffers: shared hit=2008, temp read=43 written=109
  ->  Hash Left Join  (cost=5959.16..6428.67 rows=20000 width=58) (actual time=295.813..315.664 rows=20000 loops=1)
        Hash Cond: (c.id = s.customer_id)
        Buffers: shared hit=2005, temp read=43 written=109
        ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.094..3.377 rows=20000 loops=1)
              Buffers: shared hit=217
        ->  Hash  (cost=5719.46..5719.46 rows=19176 width=48) (actual time=295.454..295.457 rows=19998 loops=1)
              Buckets: 32768  Batches: 1  Memory Usage: 1504kB
              Buffers: shared hit=1788, temp read=43 written=109
              ->  Subquery Scan on s  (cost=5288.00..5719.46 rows=19176 width=48) (actual time=255.648..285.276 rows=19998 loops=1)
                    Buffers: shared hit=1788, temp read=43 written=109
                    ->  HashAggregate  (cost=5288.00..5527.70 rows=19176 width=48) (actual time=255.646..281.101 rows=19998 loops=1)
                          Group Key: orders.customer_id
                          Batches: 5  Memory Usage: 8241kB  Disk Usage: 656kB
                          Buffers: shared hit=1788, temp read=43 written=109
                          ->  Seq Scan on orders  (cost=0.00..3788.00 rows=200000 width=14) (actual time=0.055..38.468 rows=200000 loops=1)
                                Buffers: shared hit=1788
Planning:
  Buffers: shared hit=208
Planning Time: 20.445 ms
Execution Time: 352.278 ms
```

Затем проведён отдельный парный замер pg_stat_statements: по пять полных запусков исходного и оптимизированного запроса, варианты чередовались. Это другая серия, её средние не подменяют третий EXPLAIN:

| Вариант | calls | total_ms | mean_ms | stddev_ms | hit/read | страниц/calls |
|---|---:|---:|---:|---:|---|---:|
| Исходный Q1 | 5 | 2068,896 | 413,779 | 57,451 | 10040 / 0 | 2008 |
| Оптимизированный Q1 | 5 | 1125,971 | 225,194 | 26,868 | 10040 / 0 | 2008 |

Среднее уменьшилось на 45,58% (около 1,84 раза), третий EXPLAIN — на 5,72%. Разница между сериями показывает заметную вариативность времени на рабочем компьютере; стабильная величина ускорения не гарантируется. Эквивалентность проверена `EXCEPT ALL` **в обе стороны**, включая повторяющиеся строки:

```text
original_minus_optimized | 0
optimized_minus_original | 0
```

## 4. Самостоятельная работа

### 4.1. Наибольшее stddev/mean

В исходной серии CV для Q1/Q2/Q3 = **0,1186 / 0,4707 / 0,1987**. Максимум у Q2: стандартное отклонение составляет около 47% среднего, то есть время заметно колеблется.

| Запуск | Q1, мс | Q2 pending, мс | Q3, мс | Q2 delivered, отдельный опыт, мс |
|---|---:|---:|---:|---:|
| 1 | 254,854 | 160,750 | 112,050 | 93,710 |
| 2 | 219,878 | 53,055 | 123,332 | 117,960 |
| 3 | 298,884 | 63,868 | 151,317 | 111,610 |
| 4 | 220,175 | 67,904 | 155,479 | 106,330 |
| 5 | 238,786 | 152,604 | 196,356 | 166,660 |

Проверены три гипотезы:

1. **Прогрев кэша.** У всех пяти исходных Q2 hit=1791, read=0. Первый вызов медленнее второго, но пятый снова медленный; холодный shared_buffers не объясняет эту серию. Кэш ОС и состояние процессора отдельно не измерялись.
2. **Конкуренция.** Снимки pg_stat_activity до и после серии показали 0 других активных клиентских запросов. Это не непрерывное наблюдение: краткие пересечения, фоновые процессы PostgreSQL и нагрузка Windows не исключены. Утверждать доказанную конкуренцию нельзя.
3. **Значения параметров.** В исходной серии все пять вызовов имели один status=pending, поэтому смешение параметров не причина её CV. Дополнительно выполнены пять delivered: 40227 строк против 39978 pending, среднее по приращениям округлённого total ≈119,254 мс. Эти почти одинаковые доли не дают сильного различия селективности; данный контроль не доказывает, что параметр вызвал исходную нестабильность. В pg_stat_statements оба значения входят в одну нормализованную форму, поэтому дополнительный опыт отделён от исходной таблицы и завершён до нового сброса части 4.

### 4.2. Hash Join и work_mem=64kB до индексов

Исследован точный запрос части 2.3 до создания четырёх индексов. Не каждый малый work_mem обязан дать Batches>1: планировщик может переставить соединения, а hash_mem_multiplier=2 разрешает хешу использовать больше work_mem.

| Условия | Batches Hash customers | Другой Hash | Temp read/written | Execution Time третьего запуска, мс |
|---|---:|---|---|---:|
| work_mem=4MB, множитель=2 | 1, 71kB | Parallel Hash orders: 1, 576kB | 0 / 0 | 183,475 |
| work_mem=64kB, множитель=2, исходный опыт | 1, 71kB | Parallel Hash меньшего результата JOIN: 1, 104kB | 0 / 0 | 190,873 |
| work_mem=64kB, **множитель=1**, дополнительный контроль | **2**, 39kB | Parallel Hash: 1, 104kB | **37 / 37** | 465,950 |

В обычном опыте на 64kB PostgreSQL сначала соединяет отфильтрованные orders/customers, затем меньший результат с позициями. Batches=1 честно сохранён. Дополнительное уменьшение лимита хеша до 64kB воспроизвело **Batches=2**: хеш разбит на партии с записью/чтением временных блоков. Это не результат изменения только work_mem.

Для дополнительного контроля три времени — 172,739 / 168,589 / 465,950 мс. Большой последний выброс нельзя целиком приписать 37 временным блокам; подтверждён сам spill, а точная доля его влияния на время не изолирована. В конце каждого отдельного сеанса выполнены RESET, итоговые значения — 4MB и 2.

<details>
<summary>План исходного запроса при work_mem=4MB</summary>

```text
Sort  (cost=13812.65..13815.72 rows=1227 width=71) (actual time=175.993..183.260 rows=412 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=7556
  ->  Finalize GroupAggregate  (cost=13592.12..13749.70 rows=1227 width=71) (actual time=174.069..182.939 rows=412 loops=1)
        Group Key: o.id, c.email
        Buffers: shared hit=7553
        ->  Gather Merge  (cost=13592.12..13724.14 rows=1022 width=71) (actual time=174.058..182.160 rows=839 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=7553
              ->  Partial GroupAggregate  (cost=12592.10..12606.15 rows=511 width=71) (actual time=128.626..129.166 rows=280 loops=3)
                    Group Key: o.id, c.email
                    Buffers: shared hit=7553
                    ->  Sort  (cost=12592.10..12593.38 rows=511 width=49) (actual time=128.584..128.623 rows=412 loops=3)
                          Sort Key: o.id, c.email
                          Sort Method: quicksort  Memory: 54kB
                          Buffers: shared hit=7553
                          Worker 0:  Sort Method: quicksort  Memory: 53kB
                          Worker 1:  Sort Method: quicksort  Memory: 53kB
                          ->  Hash Join  (cost=4386.17..12569.11 rows=511 width=49) (actual time=47.234..128.019 rows=412 loops=3)
                                Hash Cond: (o.customer_id = c.id)
                                Buffers: shared hit=7463
                                ->  Parallel Hash Join  (cost=3906.59..12062.85 rows=10159 width=35) (actual time=40.451..118.955 rows=8124 loops=3)
                                      Hash Cond: (oi.order_id = o.id)
                                      Buffers: shared hit=6788
                                      ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=18) (actual time=0.026..24.846 rows=200000 loops=3)
                                            Buffers: shared hit=5000
                                      ->  Parallel Hash  (cost=3846.82..3846.82 rows=4781 width=25) (actual time=40.241..40.242 rows=2708 loops=3)
                                            Buckets: 8192  Batches: 1  Memory Usage: 576kB
                                            Buffers: shared hit=1788
                                            ->  Parallel Seq Scan on orders o  (cost=0.00..3846.82 rows=4781 width=25) (actual time=0.032..38.242 rows=2708 loops=3)
                                                  Filter: (created_at > (now() - '30 days'::interval))
                                                  Rows Removed by Filter: 63959
                                                  Buffers: shared hit=1788
                                ->  Hash  (cost=467.00..467.00 rows=1007 width=30) (actual time=6.143..6.143 rows=1007 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 71kB
                                      Buffers: shared hit=651
                                      ->  Seq Scan on customers c  (cost=0.00..467.00 rows=1007 width=30) (actual time=0.988..5.771 rows=1007 loops=3)
                                            Filter: (region = 'MSK'::text)
                                            Rows Removed by Filter: 18993
                                            Buffers: shared hit=651
Planning:
  Buffers: shared hit=229
Planning Time: 8.220 ms
Execution Time: 183.475 ms
```

</details>

<details>
<summary>План исходного опыта: только work_mem=64kB</summary>

```text
SET
Sort  (cost=14078.51..14081.58 rows=1227 width=71) (actual time=183.554..190.541 rows=412 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=7556
  ->  Finalize GroupAggregate  (cost=13805.49..13963.06 rows=1227 width=71) (actual time=181.561..190.202 rows=412 loops=1)
        Group Key: o.id, c.email
        Buffers: shared hit=7553
        ->  Gather Merge  (cost=13805.49..13937.50 rows=1022 width=71) (actual time=181.544..189.374 rows=858 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=7553
              ->  Partial GroupAggregate  (cost=12805.46..12819.51 rows=511 width=71) (actual time=122.157..122.686 rows=286 loops=3)
                    Group Key: o.id, c.email
                    Buffers: shared hit=7553
                    ->  Sort  (cost=12805.46..12806.74 rows=511 width=49) (actual time=122.120..122.154 rows=412 loops=3)
                          Sort Key: o.id, c.email
                          Sort Method: quicksort  Memory: 54kB
                          Buffers: shared hit=7553
                          Worker 0:  Sort Method: quicksort  Memory: 55kB
                          Worker 1:  Sort Method: quicksort  Memory: 51kB
                          ->  Parallel Hash Join  (cost=4341.97..12782.47 rows=511 width=49) (actual time=54.828..121.622 rows=412 loops=3)
                                Hash Cond: (oi.order_id = o.id)
                                Buffers: shared hit=7463
                                ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=18) (actual time=0.019..25.093 rows=200000 loops=3)
                                      Buffers: shared hit=5000
                                ->  Parallel Hash  (cost=4338.96..4338.96 rows=241 width=39) (actual time=54.384..54.386 rows=137 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 104kB
                                      Buffers: shared hit=2439
                                      ->  Hash Join  (cost=479.59..4338.96 rows=241 width=39) (actual time=8.676..54.033 rows=137 loops=3)
                                            Hash Cond: (o.customer_id = c.id)
                                            Buffers: shared hit=2439
                                            ->  Parallel Seq Scan on orders o  (cost=0.00..3846.82 rows=4781 width=25) (actual time=0.029..44.082 rows=2708 loops=3)
                                                  Filter: (created_at > (now() - '30 days'::interval))
                                                  Rows Removed by Filter: 63959
                                                  Buffers: shared hit=1788
                                            ->  Hash  (cost=467.00..467.00 rows=1007 width=30) (actual time=8.461..8.462 rows=1007 loops=3)
                                                  Buckets: 1024  Batches: 1  Memory Usage: 71kB
                                                  Buffers: shared hit=651
                                                  ->  Seq Scan on customers c  (cost=0.00..467.00 rows=1007 width=30) (actual time=0.943..7.914 rows=1007 loops=3)
                                                        Filter: (region = 'MSK'::text)
                                                        Rows Removed by Filter: 18993
                                                        Buffers: shared hit=651
Planning:
  Buffers: shared hit=229
Planning Time: 16.559 ms
Execution Time: 190.873 ms
RESET
```

</details>

<details>
<summary>Дополнительный контроль: 64kB и hash_mem_multiplier=1, Batches=2</summary>

```text
SET
SET
Sort  (cost=14158.51..14161.57 rows=1227 width=71) (actual time=460.347..465.572 rows=412 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=7620, temp read=37 written=37
  ->  Finalize GroupAggregate  (cost=13885.48..14043.06 rows=1227 width=71) (actual time=456.127..464.913 rows=412 loops=1)
        Group Key: o.id, c.email
        Buffers: shared hit=7617, temp read=37 written=37
        ->  Gather Merge  (cost=13885.48..14017.50 rows=1022 width=71) (actual time=456.104..463.508 rows=865 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=7617, temp read=37 written=37
              ->  Partial GroupAggregate  (cost=12885.46..12899.51 rows=511 width=71) (actual time=378.238..378.997 rows=288 loops=3)
                    Group Key: o.id, c.email
                    Buffers: shared hit=7617, temp read=37 written=37
                    ->  Sort  (cost=12885.46..12886.74 rows=511 width=49) (actual time=378.191..378.262 rows=412 loops=3)
                          Sort Key: o.id, c.email
                          Sort Method: quicksort  Memory: 54kB
                          Buffers: shared hit=7617, temp read=37 written=37
                          Worker 0:  Sort Method: quicksort  Memory: 60kB
                          Worker 1:  Sort Method: quicksort  Memory: 46kB
                          ->  Parallel Hash Join  (cost=4421.97..12862.47 rows=511 width=49) (actual time=278.126..377.152 rows=412 loops=3)
                                Hash Cond: (oi.order_id = o.id)
                                Buffers: shared hit=7527, temp read=37 written=37
                                ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=18) (actual time=0.048..32.437 rows=200000 loops=3)
                                      Buffers: shared hit=5000
                                ->  Parallel Hash  (cost=4418.96..4418.96 rows=241 width=39) (actual time=277.674..277.678 rows=137 loops=3)
                                      Buckets: 1024  Batches: 1  Memory Usage: 104kB
                                      Buffers: shared hit=2503, temp read=37 written=37
                                      ->  Hash Join  (cost=486.59..4418.96 rows=241 width=39) (actual time=9.929..244.973 rows=137 loops=3)
                                            Hash Cond: (o.customer_id = c.id)
                                            Buffers: shared hit=2503, temp read=37 written=37
                                            ->  Parallel Seq Scan on orders o  (cost=0.00..3846.82 rows=4780 width=25) (actual time=0.039..99.749 rows=2707 loops=3)
                                                  Filter: (created_at > (now() - '30 days'::interval))
                                                  Rows Removed by Filter: 63960
                                                  Buffers: shared hit=1788
                                            ->  Hash  (cost=467.00..467.00 rows=1007 width=30) (actual time=9.038..9.039 rows=1007 loops=3)
                                                  Buckets: 1024  Batches: 2  Memory Usage: 39kB
                                                  Buffers: shared hit=651, temp written=9
                                                  ->  Seq Scan on customers c  (cost=0.00..467.00 rows=1007 width=30) (actual time=0.932..7.482 rows=1007 loops=3)
                                                        Filter: (region = 'MSK'::text)
                                                        Rows Removed by Filter: 18993
                                                        Buffers: shared hit=651
Planning:
  Buffers: shared hit=230
Planning Time: 16.474 ms
Execution Time: 465.950 ms
RESET
RESET
```

</details>

Дополнительно проверен Q1 при 64kB: вместо Hash Join выбран Merge Left Join, появились внешние сортировки и temp 2833/3062; третий запуск **566,932 мс**. Он показывает смену алгоритма, поэтому не выдаётся за опыт Batches>1 у Hash Join.

<details>
<summary>Дополнительный Q1 при 64kB</summary>

```text
SET
Sort  (cost=42825.55..42875.55 rows=20000 width=66) (actual time=529.327..538.782 rows=20000 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: external merge  Disk: 1336kB
  Buffers: shared hit=2064, temp read=2833 written=3062
  ->  GroupAggregate  (cost=33704.03..39751.78 rows=20000 width=66) (actual time=210.866..498.800 rows=20000 loops=1)
        Group Key: c.id
        Buffers: shared hit=2061, temp read=2505 written=2699
        ->  Merge Left Join  (cost=33704.03..38001.78 rows=200000 width=40) (actual time=210.809..411.228 rows=200002 loops=1)
              Merge Cond: (c.id = o.customer_id)
              Buffers: shared hit=2061, temp read=2505 written=2699
              ->  Index Scan using customers_pkey on customers c  (cost=0.29..748.29 rows=20000 width=26) (actual time=0.018..11.282 rows=20000 loops=1)
                    Buffers: shared hit=273
              ->  Materialize  (cost=33703.64..34703.64 rows=200000 width=22) (actual time=210.779..330.174 rows=200000 loops=1)
                    Buffers: shared hit=1788, temp read=2505 written=2699
                    ->  Sort  (cost=33703.64..34203.64 rows=200000 width=22) (actual time=210.763..285.575 rows=200000 loops=1)
                          Sort Key: o.customer_id
                          Sort Method: external merge  Disk: 6720kB
                          Buffers: shared hit=1788, temp read=2505 written=2699
                          ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.028..37.869 rows=200000 loops=1)
                                Buffers: shared hit=1788
Planning:
  Buffers: shared hit=163
Planning Time: 7.606 ms
Execution Time: 566.932 ms
RESET
```

</details>

### 4.3. Почему возможен Seq Scan при наличии индекса

До четырёх постоянных индексов создан временный `idx_lab6_orders_status`. Q2 фактически выбрал **Bitmap Heap Scan + Bitmap Index Scan**, а не Seq Scan. После трёх запусков — **37,410 мс** против исходных **66,590 мс**. План:

```text
Sort  (cost=5717.80..5816.02 rows=39287 width=39) (actual time=29.187..34.871 rows=39978 loops=1)
  Sort Key: created_at
  Sort Method: quicksort  Memory: 3416kB
  Buffers: shared hit=1827
  ->  Bitmap Heap Scan on orders  (cost=440.77..2719.86 rows=39287 width=39) (actual time=1.747..15.740 rows=39978 loops=1)
        Recheck Cond: (status = 'pending'::text)
        Heap Blocks: exact=1788
        Buffers: shared hit=1824
        ->  Bitmap Index Scan on idx_lab6_orders_status  (cost=0.00..430.95 rows=39287 width=0) (actual time=1.471..1.472 rows=39978 loops=1)
              Index Cond: (status = 'pending'::text)
              Buffers: shared hit=36
Planning:
  Buffers: shared hit=115
Planning Time: 5.218 ms
Execution Time: 37.410 ms
```

Возвращаются 39978 строк (19,99%), но `Heap Blocks: exact=1788`: заказы этого статуса распределены по всем страницам таблицы. Индекс убирает проверку status у остальных строк, но не чтение heap целиком и не сортировку created_at; shared hit даже вырос с 1791 до 1827 из-за страниц индекса. В иной оценке стоимости и при большой доле/разбросе подходящих строк Seq Scan может оказаться дешевле множества обращений через индекс. В данной среде выбран Bitmap; искусственно отключать его ради ожидаемого Seq Scan не потребовалось. Временный индекс удалён, состав постоянных индексов не изменён сверх четырёх обязательных.

### 4.4. Внешние ключи и удаление заказа

До индексов запрос преподавателя нашёл **orders.customer_id, order_items.order_id, order_items.product_id**. PK и UNIQUE индексируются автоматически, FK — нет. После четырёх индексов без собственного подходящего индекса остаётся только order_items.product_id, что соответствует заданному составу индексов.

FK order_items.order_id имеет **ON DELETE CASCADE**. Поэтому при DELETE заказа PostgreSQL сам удаляет связанные позиции, а не запрещает операцию. Для проверки выполнены оба варианта, каждый три раза в транзакции с ROLLBACK:

| Вариант | FK trigger до, мс | FK trigger после, мс | Execution Time до/после, мс |
|---|---:|---:|---|
| DELETE orders id=1 с каскадом трёх позиций | 45,811 | 3,482 | 46,211 / 3,800 |
| Пример преподавателя: сначала DELETE позиций, затем EXPLAIN DELETE заказа | 36,127 | 0,258 | 36,320 / 0,436 |

Во втором варианте время предварительного DELETE позиций **не входит** в Execution Time EXPLAIN удаления заказа. Даже при отсутствии позиций триггеру без индекса приходилось искать их полным сканированием 600000 строк. Индекс order_id ускорил поиск; после отката заказ 1 и его три позиции присутствуют.

<details>
<summary>Каскадный DELETE до индекса</summary>

```text
BEGIN
Delete on orders  (cost=0.42..8.44 rows=0 width=0) (actual time=0.145..0.146 rows=0 loops=1)
  Buffers: shared hit=12
  ->  Index Scan using orders_pkey on orders  (cost=0.42..8.44 rows=1 width=6) (actual time=0.055..0.056 rows=1 loops=1)
        Index Cond: (id = 1)
        Buffers: shared hit=7
Planning:
  Buffers: shared hit=64
Planning Time: 2.429 ms
Trigger for constraint order_items_order_id_fkey: time=45.811 calls=1
Execution Time: 46.211 ms
ROLLBACK
```

</details>

<details>
<summary>Каскадный DELETE после индекса</summary>

```text
BEGIN
Delete on orders  (cost=0.42..8.44 rows=0 width=0) (actual time=0.136..0.137 rows=0 loops=1)
  Buffers: shared hit=12
  ->  Index Scan using orders_pkey on orders  (cost=0.42..8.44 rows=1 width=6) (actual time=0.062..0.062 rows=1 loops=1)
        Index Cond: (id = 1)
        Buffers: shared hit=7
Planning:
  Buffers: shared hit=93
Planning Time: 3.348 ms
Trigger for constraint order_items_order_id_fkey: time=3.482 calls=1
Execution Time: 3.800 ms
ROLLBACK
```

</details>

<details>
<summary>Буквальный пример преподавателя до индекса</summary>

```text
BEGIN
DELETE 3
Delete on orders  (cost=0.42..8.44 rows=0 width=0) (actual time=0.088..0.088 rows=0 loops=1)
  Buffers: shared hit=12
  ->  Index Scan using orders_pkey on orders  (cost=0.42..8.44 rows=1 width=6) (actual time=0.042..0.042 rows=1 loops=1)
        Index Cond: (id = 1)
        Buffers: shared hit=7
Planning:
  Buffers: shared hit=23
Planning Time: 2.311 ms
Trigger for constraint order_items_order_id_fkey: time=36.127 calls=1
Execution Time: 36.320 ms
ROLLBACK
```

</details>

<details>
<summary>Буквальный пример преподавателя после индекса</summary>

```text
BEGIN
DELETE 3
Delete on orders  (cost=0.42..8.44 rows=0 width=0) (actual time=0.080..0.081 rows=0 loops=1)
  Buffers: shared hit=9
  ->  Index Scan using orders_pkey on orders  (cost=0.42..8.44 rows=1 width=6) (actual time=0.030..0.031 rows=1 loops=1)
        Index Cond: (id = 1)
        Buffers: shared hit=4
Planning:
  Buffers: shared hit=48
Planning Time: 3.183 ms
Trigger for constraint order_items_order_id_fkey: time=0.258 calls=1
Execution Time: 0.436 ms
ROLLBACK
```

</details>

## 5. Итоговый контроль

Строки: **customers=20000, products=1000, orders=200000, order_items=600000, audit_log=0, price_history=0**. После UPDATE/DELETE с ROLLBACK отпечатки всех данных совпали с состоянием после наполнения:

| Таблица | MD5 упорядоченного JSONB всех строк до и после DML |
|---|---|
| customers | 2c8efbdb83ee56a8f35e5e0730bce3d8 |
| products | b433a5b0ba5b60bcb25fb8e9fc93f25a |
| orders | 2345a316302652051c986f2fa8f0ae49 |
| order_items | 899574c0187403c855020a4784cfdf89 |
| audit_log | d751713988987e9331980363e24189ce |
| price_history | d751713988987e9331980363e24189ce |

Это проверка тождественности  данных. Идентификаторы sequence: customers=20000, products=1000, orders=200000, order_items=600000 (is_called=true); audit_log/price_history=1 (false). Пробные nextval не вызывались.

Проверены **15 валидных ограничений, 11 валидных/готовых индексов, 6 политик**, RLS включён у customers и orders. Сравнение схемы до/после показало только четыре добавленных индекса и расширение. Роли и членство совпали с исходными; ACL и политики сохранены. Под analyst_ivanova при app.current_region=MSK видны 1007 клиентов; app_backend видит только pending=39978 и processing=39803; eshop_manager видит 200000 заказов. У app_backend есть SELECT на orders. Отсутствующих родителей позиций — 0, открытых экспериментальных транзакций — 0.

Настройки: work_mem=4096kB, hash_mem_multiplier=2, shared_preload_libraries=pg_stat_statements, log_min_duration_statement=500ms, log_lock_waits=on, logging_collector=on, lc_messages=C. Исходный log_line_prefix сохранён: `%t [%p]: [%l-1] user=%u,db=%d,app=%a,client=%h ` (с завершающим пробелом). wal_level=replica, archive_mode=on, archive_timeout=60, archive_command не изменён. При контрольном замере archived_count=66, failed_count=0, последний архивированный WAL **000000010000000000000046**, last_archived_time **2026-12-04 18:09:49.009672+03**.

База соответствует предварительным условиям ЛР7; распределение статусов для следующего задания не менялось. pgBadger остаётся единственным невыполненным **опциональным** этапом. Обязательные части, итоговое задание и четыре самостоятельных пункта подтверждены фактическими измерениями.
