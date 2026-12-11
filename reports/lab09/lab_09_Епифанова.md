# Лабораторная работа №9

## Flyway: миграции схемы eshop. Migration Plan и Runbook

**Студент:** Епифанова Татьяна  
**Группа:** ПИ 4-2  
**Среда:** Windows 10, PostgreSQL 17.11 x64, Flyway Community Edition 10.22.0, DBeaver Community 26.2.0, PgBouncer 1.26.1.

## 1. Цель, источники и исходное состояние

Подключить Flyway к существующей базе, выполнить миграции схемы, исследовать проверку контрольных сумм и транзакционный откат ошибки, подготовить планы изменений и процедуру деплоя.

Изучены [оригинальная ЛР9](https://github.com/sayr777/dba/blob/main/labs/lab_09/lab_09.md), [лекция №12](https://github.com/sayr777/dba/blob/main/lectures/lec_12/lec_12.md), [справочник Flyway](https://github.com/sayr777/dba/blob/main/wiki/tools/flyway.md), [инструкция студентам](https://github.com/sayr777/dba/blob/main/student-work/INSTRUCTIONS.md), [шаблон плана V003](https://github.com/sayr777/dba/blob/main/student-work/templates/lab_09_migration_plan_V003.md), [шаблон Runbook](https://github.com/sayr777/dba/blob/main/wiki/artifacts/deployment-runbook.md) и принятые [ЛР2](../lab02/lab_02_Епифанова.md), [ЛР6](../lab06/lab_06_Епифанова.md), [ЛР7](../lab07/lab_07_Епифанова.md), [ЛР8](../lab08/lab_08_Епифанова.md). Локальный текст ЛР9 совпал с [оригиналом на GitHub](https://github.com/sayr777/dba/blob/main/labs/lab_09/lab_09.md), проверенным по HTTPS без Git.

Старые SQL-шаблоны преподавателя расходятся с актуальной ЛР9: в них другие категории, поля промокодов и отсутствующие в нашей базе столбцы представления. Использован SQL **из актуального задания**: категории по цене, discount_pct и две фиксированные даты, сводка по имени/региону/статусу. V004 взята из самостоятельного задания. Смысл исходной схемы не заменялся.

Проверены localhost:5432/eshop, рабочая роль и владелец postgres, служба postgresql-x64-17, каталог данных C:\PostgreSQL_data. Исходно — **20000 / 1000 / 200000 / 600000 / 0 / 0** строк, всего 821000; 16 валидных индексов, 15 ограничений, 6 политик RLS. Все 20000 телефонов зашифрованы, открытый столбец содержит маску `***`. Объектов categories, promo_codes, orders_summary и flyway_schema_history до работы не было. Места на диске достаточно для страховки и миграций.

Сохранены роли, членство, ACL, настройки autovacuum orders, расширения и параметры безопасности. Локальное trust для отдельных ролей — ранее согласованное ограничение ЛР8; пароли и HBA в этой работе не менялись. Обязательные TLS и SCRAM для app_backend сохранены.

### Страховка и сохранность

Создан защищённый custom-дамп **C:\backup\eshop\lab09\pre_lab9.dump**, **12348682 байта**, **84 записи TOC**. SHA-256:

```text
017B30DBB88162E0644AF5379D3A59A3813507BE1BD3E163973C0B9A0F78BEEC
```

Дамп реально восстановлен в отдельную **eshop_lab9_test**. Отпечатки шести таблиц совпали. pg_dump не сохранил прежние явные GRANT двух представлений расширения pg_stat_statements; они сохранены во внешнем `restore_extension_acl.sql` и применены **только к проверочной БД**. После этого определения индексов/ограничений, политики, ACL, роли и расширения совпали с источником. Ключ шифрования не читался и в миграции не передавался.

Основные разовые команды; страховка создана до baseline:

```powershell
$pg = 'C:\Program Files\PostgreSQL\17\bin'
$copy = 'C:\backup\eshop\lab09'
$dsn = 'host=localhost port=5432 user=postgres sslmode=verify-full sslrootcert=C:/DBA_private/lab8/tls/postgresql.crt'
& "$pg\pg_dump.exe" -w -d "$dsn dbname=eshop" -Fc -f "$copy\pre_lab9.dump"
& "$pg\pg_restore.exe" --list "$copy\pre_lab9.dump"
& "$pg\createdb.exe" -w "--maintenance-db=$dsn dbname=postgres" eshop_lab9_test
& "$pg\pg_restore.exe" -w -d "$dsn dbname=eshop_lab9_test" --exit-on-error "$copy\pre_lab9.dump"
# Затем дополнение ACL и сравнение данных/каталога: именованные блоки SQL-файла.
```

Каталог страховки защищён ACL текущего пользователя Windows, SYSTEM и администраторов. Дамп содержит ciphertext, но не рабочий ключ. Он позволяет вернуться к состоянию ЛР8; откат всей базы также потерял бы последующие изменения схемы и истории, поэтому не используется вместо диагностики отдельных миграций.

Все дополнительные SQL-проверки собраны в [01_migration_checks.sql](sql/01_migration_checks.sql). Он выполняется **по именованным блокам**, не целиком: есть проверки разных стадий, ролей и административной консоли PgBouncer. Миграции находятся только в migrations и запускаются Flyway. SQL и оформление подготовлены с помощью ИИ; результаты получены на локальном стенде. На защите требуется самостоятельно объяснить методику и выводы.

## 2. Часть 1. Установка и настройка Flyway

Flyway отсутствовал в PATH. Установлен официальный Windows x64-дистрибутив **10.22.0** из проверенной в курсе ветки 10.x; PostgreSQL 17.11 поддерживается фактическим успешным запуском. Архив, JRE, JDBC и программы размещены вне проекта. Источник — [Redgate CLI](https://documentation.red-gate.com/flyway/reference/usage/command-line).

```powershell
$url = 'https://download.red-gate.com/maven/release/com/redgate/flyway/flyway-commandline/10.22.0/flyway-commandline-10.22.0-windows-x64.zip'
$download = Join-Path $env:TEMP 'codex-lab09\flyway.zip'
New-Item (Split-Path $download) -ItemType Directory -Force | Out-Null
Invoke-WebRequest $url -OutFile $download
Expand-Archive $download -DestinationPath C:\tools
$flyway = 'C:\tools\flyway-10.22.0\flyway.cmd'
& $flyway --version
# Flyway Community Edition 10.22.0 by Redgate
```

Использован полный путь, поэтому постоянный PATH не изменялся. Команды далее выполняются из **lab9/eshop-migrations** с `-configFiles=flyway.toml`.

[flyway.toml](eshop-migrations/flyway.toml) задаёт прямой JDBC-доступ к eshop:5432, public, TLS **verify-full** с существующим доверенным сертификатом; PgBouncer для DDL не используется. Пароля в файле нет. В другой защищённой среде пароль передаётся через FLYWAY_PASSWORD, а не аргумент командной строки.

| Параметр | Значение и назначение |
|---|---|
| locations | filesystem:./migrations; запуск из eshop-migrations |
| cleanDisabled | true — защита от удаления схемы |
| baselineOnMigrate | false — только осознанное явное базирование |
| validateOnMigrate | true — проверка применённых файлов перед миграцией |
| outOfOrder | false — запрет позднего применения пропущенных младших версий |
| validateMigrationNaming | true — ошибочное имя не должно молча потеряться |
| initSql | lock_timeout=5s, statement_timeout=60s только на соединениях Flyway |

В TOML версии 10.22 schemas и initSql размещаются в environments.default; общие параметры — в flyway. Ограничения времени не стали глобальными настройками PostgreSQL. До первой миграции info подтвердил соединение с нужной базой и отсутствие истории.

## 3. Часть 2. Baseline и версионные миграции

### 3.1. Baseline существующей схемы

```powershell
& $flyway '-configFiles=flyway.toml' baseline -baselineVersion=1 -baselineDescription=initial_eshop_schema
& $flyway '-configFiles=flyway.toml' info
```

Фактический результат: `Successfully baselined schema with version: 1`. В истории — версия **1**, тип **BASELINE**, описание **initial_eshop_schema**, success=true; V002 — Pending. Отпечатки всех исходных данных после baseline совпали с состоянием до него.

Baseline создаёт историю и начальную отметку версии, но **не** создаёт исходные таблицы, не проверяет автоматически всю схему и не заменяет резервную копию. Файл V001 не нужен. Для развёртывания с нуля сначала потребуется восстановленная исходная схема, а затем эти миграции.

![Baseline и Pending V002](screenshots/01_baseline.png)

### 3.2. V002 — категории товаров

[V002__add_products_category.sql](eshop-migrations/migrations/V002__add_products_category.sql) создаёт categories с PK/UNIQUE, добавляет nullable FK products.category_id, распределяет существующие товары по цене и добавляет комментарий «Категории товаров». Цены и остальные исходные столбцы products не изменяются.

Последовательность: info → validate → migrate → info → SQL-проверки. В **10.22** отдельный validate до первого migrate вернул:

```text
Detected resolved migration not applied to database: 002.
```

Это сообщение об ожидающей новой миграции, а не о повреждении применённого файла. Игнорирование ошибок не настраивалось. migrate со включённым validateOnMigrate проверил историю и применил V002 успешно; встроенная проверка допускает ожидающие новые файлы.

| Категория | Условие исходной цены | Товаров |
|---|---|---:|
| Электроника | price >= 5000 | 479 |
| Периферия | 1000 <= price < 5000 | 413 |
| Аксессуары | price < 1000 | 108 |

Товаров 1000, без категории **0**, неверно распределённых **0**. Внешний ключ валиден. Пробный запуск на восстановленной копии — **92 мс**, основной — **96 мс** по истории Flyway.

### 3.3. V003 — промокоды

До применения подготовлен [Migration Plan V003](eshop-migrations/migration_plan_V003.md). Проверены активные транзакции и ожидания блокировок: препятствий не было. Выполнены пробная миграция и безопасные SQL-тесты в отдельной БД, затем migrate и info в eshop.

[V003__create_promo_codes.sql](eshop-migrations/migrations/V003__create_promo_codes.sql) создаёт PK, UNIQUE code, discount_pct NUMERIC(5,2) с CHECK 1–99, valid_until и is_active DEFAULT true. orders.promo_code_id допускает NULL и ссылается на promo_codes.

| code | discount_pct | valid_until | is_active |
|---|---:|---|---|
| WELCOME10 | 10.00 | 2025-12-31 | true |
| SALE20 | 20.00 | 2024-10-01 | true |

Даты оставлены по заданию: это значения предметной области. Справочник содержит **2** строки; orders — **200000**, все прежние promo_code_id — NULL. Пробный запуск — **46 мс**, основной — **37 мс**. Это учебные измерения, не гарантии будущей длительности.

Отрицательные тесты действительно дали **23505 (UNIQUE)**, **23514 (CHECK)** и **23503 (FK)**. Корректная тестовая вставка промокода и заказа со ссылкой прошла; после ROLLBACK тестовых строк нет. Явные отрицательные id не расходовали последовательности. total_amount=100.00 осталась 100.00 при скидке 15%: миграция хранит промокод, но не реализует расчёт скидок.

Для FK-теста существующий заказ выбирается запросом с LIMIT 1 и FOR UPDATE. Перед UPDATE проверяются наличие строки и отсутствие родительского промокода с тестовым id. Ошибка **23503** обработана отдельно; после общего ROLLBACK исходные заказы и их отпечатки сохранены. Фиксированный id заказа для проверки не требуется.

![Успешные V002 и V003](screenshots/02_versioned_migrations.png)

## 4. Часть 3. Специальные ситуации

### 4.1. Repeatable migration

[R__orders_summary_view.sql](eshop-migrations/migrations/R__orders_summary_view.sql) использует оригинальные SELECT, JOIN и GROUP BY по имени клиента, региону и статусу. Возвращаются customer_name, region, status, order_count, total_revenue. CREATE OR REPLACE допускает повторное выполнение.

Дополнение для PostgreSQL 17 — **security_invoker=true**: права и RLS проверяются для вызывающей роли, а не обходятся через владельца представления postgres. Дополнительные права пользователям не выдавались.

Первое применение: checksum **942346999**, **24 мс**. Затем в тот же R-файл добавлен COMMENT ON VIEW без изменения столбцов и агрегатов. Повторный migrate выполнил R ещё раз: checksum **1074088391**, **25 мс**. В истории сохранились оба выполнения; info показывает **Superseded** и **Success**. Третий migrate без изменения файла сообщил: `Schema "public" is up to date. No migration necessary.` Новая запись не появилась.

| Проверка представления | Фактический результат |
|---|---:|
| Групп под postgres | 44464 |
| Сумма order_count | 200000 |
| Сумма total_revenue | 999393484.68 |
| Различий с исходным GROUP BY, EXCEPT ALL в обе стороны | 0 |

С SET LOCAL ROLE analyst_ivanova и регионом MSK видны **1007 клиентов**, но **0 строк сводки**: для аналитика нет разрешающей SELECT-политики на orders, и RLS применяет запрет по умолчанию. Исходный JOIN под этой же ролью также возвращает 0; различий со сводкой нет. Без контекста региона и customers, и сводка возвращают 0. session_user при SET ROLE остаётся postgres, current_user становится analyst_ivanova; после ROLLBACK контекст восстановлен.

![Повторное применение R и история](screenshots/03_repeatable.png)

### 4.2. Validate и checksum mismatch

После успешного validate точные байты V002 сохранены вне проекта. Временно изменён текст COMMENT ON TABLE с «Категории товаров» на «Категории товаров: проверка checksum». Это изменение действительно меняет checksum; SQL изменённого файла **не выполнялся**.

И validate, и последующий migrate завершились с exit=1:

```text
ERROR: Validate failed: Migrations have failed validation
Migration checksum mismatch for migration version 002
-> Applied to database : -1034127604
-> Resolved locally    : -1345620063
```

![Ошибка checksum и блокировка migrate](screenshots/04_checksum_mismatch.png)

V002 восстановлена побайтно, без repair. validate снова успешен. SHA-256 финального файла и сохранённого оригинала совпали:

```text
4B3B120168AEA338F20055E02794BC625A25CD69567F7F1CA5A248FC1EFE5B98
```

Изменение успешной V не является способом обновления схемы: для этого создают следующую V. Восстановление исходного файла устранило именно причину расхождения, не подменяя историю.

### 4.3. Repair

Вызов repair выполнен в **eshop_lab9_test** после диагностики ошибочной V004, описанной ниже. К этому моменту V002 восстановлена, используются те же TOML и locations, правильная целевая база; необъяснимых расхождений нет. История вручную не редактировалась.

```text
Repair of failed migration in Schema History table "public"."flyway_schema_history"
not necessary. No failed migration detected.
Successfully repaired schema history table "public"."flyway_schema_history"
(execution time 00:00.110s).
```

В PostgreSQL ошибочная транзакционная миграция откатилась вместе с записью о выполнении; удалять Failed было нечего. Для исправления этой ошибки repair не требовался, вызов демонстрирует его фактическое поведение.

repair работает с **метаданными истории**: может удалять неуспешные записи, согласовывать checksum/описание/тип применённых файлов, помечать отсутствующие миграции удалёнными. Поэтому ему нужны правильные locations. Команда не откатывает SQL и не восстанавливает данные; автоматический вызов после любой ошибки способен скрыть нежелательное изменение истории. Эти свойства сверены с [документацией Redgate](https://documentation.red-gate.com/flyway/reference/commands/repair).

## 5. Часть 4. Migration Plan и Runbook

Подготовлены [план V003](eshop-migrations/migration_plan_V003.md), [план V004](eshop-migrations/migration_plan_V004.md) и [deployment_runbook.md](eshop-migrations/deployment_runbook.md). Документы включают цель, среду, предусловия, блокировки, ограничения времени, проверку результата и действия при сбое. V003 проверена на отдельной восстановленной БД до основной eshop.

Для orders учтены 200000 строк и nullable FK; для customers — 20000 клиентов, постоянный DEFAULT и сохранение ciphertext. Лимиты 5 с/60 с — выбранные защитные пределы соединений Flyway, а не вымышленные длительности. Добавление столбца требует блокировки даже при быстром выполнении. Проверяется совместимость запросов приложения, особенно позиционных INSERT/SELECT *.

После успешной миграции дефекты исправляют следующей V. Полный возврат требует согласованной копии данных, схемы и истории; ручное удаление объектов не отменяет Success. Дополнительный индекс на code не нужен — его создаёт UNIQUE.

Документы предназначены для **будущего production**: окно и ответственные подлежат согласованию. На стенде проверены SQL smoke-tests с откатом; реальное приложение и production-деплой не тестировались. В Runbook коды завершения Flyway проверяются после каждого вызова. Согласованные Pending допускаются только одноразовой предварительной проверкой; итоговый validate остаётся строгим.

## 6. Самостоятельная работа

### 6.1. V004 — loyalty_points

Созданы [V004__add_customer_loyalty_points.sql](eshop-migrations/migrations/V004__add_customer_loyalty_points.sql) и отдельный Migration Plan. Оригинальный тип **INTEGER DEFAULT 0**, дополнительных CHECK/NOT NULL нет. Сначала выполнен эксперимент ошибки в отдельной БД, затем исправленная миграция проверена там и применена в основной eshop.

| Проверка после исправления | Результат |
|---|---:|
| customers | 20000 |
| loyalty_points=0 | 20000 |
| NULL в сохранённых строках | 0 |
| Зашифрованных / замаскированных телефонов | 20000 / 20000 |
| Проверочный запуск V004 в eshop_lab9_test | 29 мс |
| Основной запуск V004 в eshop | 13 мс |

Вставка тестового клиента без loyalty_points вернула **0**, явный UPDATE в NULL прошёл. Обе операции откатились; тестовых клиентов 0. DEFAULT заполняет пропущенное значение, но сам по себе не запрещает NULL.

### 6.2. Ошибочная ещё не применённая V004

В **отдельной eshop_lab9_test**, как требует оригинал, временно использован фрагмент:

```sql
ALTERX TABLE customers
ADD COLUMN loyalty_points INTEGER DEFAULT 0;
```

Фактический migrate: **exit=1, SQLSTATE 42601**, `syntax error at or near "ALTERX"`, `Changes successfully rolled back.` После ошибки info показывал V004 **Pending**, в flyway_schema_history строки V004 не было, столбцов loyalty_points — **0**. В основной eshop ошибочный SQL не запускался.

![Синтаксическая ошибка и отсутствие частичных изменений](screenshots/05_failed_v004.png)

Восстановлен правильный файл, проверено отсутствие частичного DDL, выполнен учебный repair с результатом «No failed migration detected». Повторный migrate применил V004 и ожидавшее обновление R, затем info и validate подтвердили успех. Основная V004 после этого применена успешно. В проекте сохранена только окончательная V004.

Для отдельной учебной БД использовалось временное переопределение URL; конфигурация проекта и locations оставались теми же. Последовательность команд **на этапе, когда V004 ещё не применена**, после диагностики ошибки и восстановления корректного файла:

```powershell
$previousUrl = $env:FLYWAY_URL
try {
    $env:FLYWAY_URL = 'jdbc:postgresql://localhost:5432/eshop_lab9_test?sslmode=verify-full&sslrootcert=C:/DBA_private/lab8/tls/postgresql.crt&ApplicationName=lab09_flyway_test'
    & $flyway '-configFiles=flyway.toml' repair
    & $flyway '-configFiles=flyway.toml' migrate
    & $flyway '-configFiles=flyway.toml' info
    & $flyway '-configFiles=flyway.toml' validate
} finally { $env:FLYWAY_URL = $previousUrl }
```

Затем в основной eshop выполнен migrate с обычным URL из TOML. Ошибочную версию нельзя оставлять доступной параллельному запуску миграций; на учебном стенде миграции выполнялись последовательно.

Техническое ограничение кадра ошибки: консоль Flyway 10.22 некорректно отобразила кириллические части диагностического пути. Имя SQL-файла, SQLSTATE и сообщение ошибки читаются; сами файлы и русское имя отчёта проверены как UTF-8. Изображение не ретушировалось.

### 6.3. Правила именования

`V004__add_customer_loyalty_points.sql`: **V** — версионная миграция, **004** — номер, **__** — разделитель, далее описание. Версии сравниваются численно и применяются по возрастанию; успешный V-файл остаётся неизменным. `R__orders_summary_view.sql` не имеет версии; выполняется после ожидающих V, повторно — при изменении checksum. CREATE OR REPLACE позволяет обновить представление без дубликата. Изменение данных таблиц само по себе R не перезапускает. См. [versioned](https://documentation.red-gate.com/flyway/flyway-concepts/migrations/versioned-migrations) и [repeatable migrations](https://documentation.red-gate.com/flyway/flyway-concepts/migrations/repeatable-migrations).

| Пример | Объяснение |
|---|---|
| V004_add_customer.sql | Одно подчёркивание: нет обязательного разделителя версии и описания; не соответствует стандартному шаблону |
| V003_create_promo_codes.sql из wiki | Та же ошибка разделителя |
| v003__create_promo_codes.sql из wiki | Строчная v не соответствует настроенному префиксу V |
| V3__create_promo_codes.sql из wiki | Без ведущих нулей допустимо для Flyway: версия числовая. Это отступление от стиля курса, а не синтаксическая ошибка; вместе с V003 получится одна и та же версия, так оставлять нельзя |

Практическая проверка неверного имени оригиналом не требуется. Неправильно названные файлы в проект не добавлялись; validateMigrationNaming=true обеспечивает строгую проверку будущих файлов.

### Краткие ответы на контрольные вопросы лекции

1. Изменение успешной V нарушает checksum: validate останавливается; нужен исходный файл или следующая V.
2. V выполняется один раз, R — после изменения checksum; R подходит для представлений и функций с безопасным повторным определением.
3. Baseline отмечает исходную версию непустой схемы. Без него Flyway не принимает неизвестную непустую схему как управляемую автоматически.
4. Repair исправляет метаданные истории; SQL и данные не откатывает.
5. cleanDisabled защищает от случайного удаления объектов и данных схемы.
6. Migration Plan отвечает «что меняем и с какими рисками», Runbook — «кто и в каком порядке выполняет и проверяет действия».
7. Для индекса на 3 млн строк в плане нужны объём и размер, замеры на копии, блокировки/CONCURRENTLY, место на диске, окно, права, остановка/удаление невалидного индекса и критерии успеха. Время нельзя брать из примера без измерений.
8. При производственном ревью разработчик проверяет SQL, аналитик — смысл и совместимость, DBA — блокировки/права/восстановление, DevOps — процедуру запуска и секреты. На стенде внешнее MR-ревью не имитировалось.

## 7. Итоговая проверка

Выполнены финальные **info → validate → контрольный migrate** без изменения файлов:

```powershell
& $flyway '-configFiles=flyway.toml' info
& $flyway '-configFiles=flyway.toml' validate
& $flyway '-configFiles=flyway.toml' migrate
```

```text
Schema version: 004
Successfully validated 6 migrations (execution time 00:00.119s)
```

Контрольный migrate:

```text
Successfully validated 6 migrations (execution time 00:00.116s)
Current version of schema "public": 004
Schema "public" is up to date. No migration necessary.
```

![Финальные info и validate](screenshots/06_final_flyway.png)

История основной eshop содержит **6 реальных записей**, все success=true:

| rank | Версия / файл | Тип / состояние info | checksum | execution_time, мс |
|---:|---|---|---:|---:|
| 1 | 1 — initial_eshop_schema | BASELINE / Baseline | NULL | 0 |
| 2 | V002__add_products_category.sql | SQL / Success | -1034127604 | 96 |
| 3 | V003__create_promo_codes.sql | SQL / Success | 1878343713 | 37 |
| 4 | R__orders_summary_view.sql, первое применение | SQL / Superseded | 942346999 | 24 |
| 5 | R__orders_summary_view.sql, актуальное | SQL / Success | 1074088391 | 25 |
| 6 | V004__add_customer_loyalty_points.sql | SQL / Success | 269926385 | 13 |

Повторные info/validate/migrate не добавили записей. Временные метки installed_on сохранены в базе и подлинных кадрах, не заменены датами оформления.

### Данные, структура и безопасность

| Таблица | До миграций | После миграций |
|---|---:|---:|
| customers | 20000 | 20000 |
| products | 1000 | 1000 |
| orders | 200000 | 200000 |
| order_items | 600000 | 600000 |
| audit_log | 0 | 0 |
| price_history | 0 | 0 |
| categories | отсутствовала | 3 |
| promo_codes | отсутствовала | 2 |
| flyway_schema_history | отсутствовала | 6 |

Отпечатки получены упорядоченным агрегированием MD5 исходных строк, исключая только новые столбцы. Для пустых таблиц агрегат NULL; количество 0 проверено отдельно. Все значения **до и после совпали**:

| Объект | MD5 исходных значений |
|---|---|
| customers | 20892d79ae8d8f67e44e6349d756d2b0 |
| products | 2e07d86b6c5098745e2bb7db892de682 |
| orders | 422032d376825cff0c4a489b9927a13a |
| order_items | 51dc2493a51b95d885b2ce8b1311a370 |
| Упорядоченный ciphertext phone_encrypted | 9f2402e9f5555b0ca86d6ec8ccb1c399 |

Это контроль случайного изменения учебных данных, не криптографическое доказательство защиты от намеренной подмены. 20000 ciphertext сохранены побайтно по контрольному агрегату, 20000 масок сохранены; открытых телефонов нет. Ключ не требовался и в сдаваемых материалах отсутствует.

Распределение статусов прежнее: delivered **170033**, cancelled **10098**, shipped **10036**, processing **5911**, pending **3922**. Все 16 исходных индексов сохранены; добавились 4 индекса PK/UNIQUE справочников и 2 служебных индекса истории — всего **22**, все indisvalid/indisready=true. Сохранены 15 исходных ограничений; добавлены 7 ограничений предметной области и PK истории — всего **23**, все валидированы. Новые внешние ключи не имеют «осиротевших» ссылок.

Исходные последовательности не изменились относительно страховки: customers=20001, products=1000, orders=200000, order_items=600000; audit_log/price_history не вызывались. Новые categories=3, promo_codes=2. Значение customers=20001 унаследовано от ЛР8.

Все исходные строки каталога индексов, ограничений, политик, прав, ролей и членства найдены в итоговой сверке без изменений. Шесть RLS-политик сохранены; customers и orders по-прежнему с RLS. Для orders оставлены autovacuum_vacuum_scale_factor=0.01 и autovacuum_analyze_scale_factor=0.005. Расширения: pg_stat_statements **1.11**, pgaudit **17.2**, pgcrypto **1.3**.

Аудит продолжает регистрировать DDL Flyway. Фактический фрагмент действующего журнала, только значимые поля до текста SQL:

```text
2026-12-07 20:19:46 MSK [17728]: [1-1] user=postgres,db=eshop,app=lab09_flyway,client=127.0.0.1 LOG: AUDIT: SESSION,1,1,DDL,ALTER TABLE,TABLE,public.customers
```

log_min_duration_statement=500ms, log_lock_waits=on и collector=on сохранены. pg_stat_statements содержит записи запросов eshop. WAL: archived_count **130**, failed_count **0**, последний проверенный архив **000000010000000000000086**, 16777216 байт; файл существует во внешнем WAL-архиве. Счётчик вырос относительно исходных 113, время записи — техническое свидетельство работы архивирования.

Прямое и пуловое подключения app_backend с verify-full возвращают **9833 заказа**, TLSv1.3 / TLS_AES_256_GCM_SHA384. PgBouncer вновь запущен с прежним конфигом как фоновый процесс; режим transaction, default_pool_size=10, reserve_pool_size=5, SCRAM, client TLS=require, server TLS=verify-full. Его административная консоль и SHOW POOLS работают. Это остаётся процессом, не автоматически установленной службой.

![Итоговая eshop под postgres: дерево таблиц, представление и количества](screenshots/07_final_eshop_state.png)

Открытых экспериментальных транзакций, ожиданий блокировок и тестовых строк нет. Временные work_mem/enable_seqscan не задавались; действуют 4MB/on. Страховка хранится вне проекта. Предыдущие лабораторные не изменены; их сохранённые SHA-256 совпали. Предварительные требования ЛР10 проверены: Flyway настроен, V002–V004 успешны; выполнение ЛР10 не начиналось.

После сохранения результатов проверочная eshop_lab9_test удалена штатной dropdb только после проверки имени, владельца и отсутствия других подключений (`test_cleanup_guard`). Основная eshop и остальные базы не удалялись; проверенная страховка сохранена.

## 8. Вывод

Существующая eshop принята под управление Flyway без пересоздания исходной схемы. Категории, промокоды, сводное представление и баллы добавлены через реальные миграции. Проверены повторное выполнение R, остановка при изменении успешной V и транзакционный откат синтаксической ошибки в отдельной базе. Схема актуальна, validate проходит; контрольный migrate не меняет её повторно. Данные, ciphertext и настройки безопасности сохранены. Планы и Runbook разделяют учебные результаты и условия будущего production-деплоя.

## 9. Чек-лист преподавателя «работа зачтена»

- [x] flyway.toml создан с cleanDisabled=true.
- [x] flyway baseline выполнен; flyway_schema_history содержит запись.
- [x] V002 и V003 применены; flyway info показывает Success для обоих.
- [x] R__orders_summary_view создан; view orders_summary существует.
- [x] flyway validate выявляет изменённый файл — checksum mismatch.
- [x] migration_plan_V003.md и Runbook заполнены.

Самостоятельная работа: **V004 и отдельный план выполнены; ошибка/исправление в отдельной учебной БД проверены; правила именования объяснены**. Дополнительно подтверждены финальные info/validate/migrate, сохранность данных, TLS, RLS, аудита и PgBouncer.
