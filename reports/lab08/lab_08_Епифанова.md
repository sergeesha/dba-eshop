# Лабораторная работа №8

## Информационная безопасность eshop: pgAudit, TLS, шифрование

**Студент:** Епифанова Татьяна  
**Группа:** ПИ 4-2  
**Среда:** Windows 10, PostgreSQL 17.11 x64, DBeaver Community 26.2.0, PgBouncer 1.26.1

## 1. Цель, источники и подготовка

Включить аудит действий и чтения персональных данных, защитить соединения TLS, зашифровать телефоны клиентов и оценить состояние защиты по ИБ-чек-листу.

Использованы [оригинальная ЛР8](https://github.com/sayr777/dba/blob/main/labs/lab_08/lab_08.md), [LAB_08.md](https://github.com/sayr777/dba/blob/main/labs/lab_08/lab_08.md), [лекция №11](https://github.com/sayr777/dba/blob/main/lectures/lec_11/lec_11.md), [шаблон ИБ-чек-листа](https://github.com/sayr777/dba/blob/main/student-work/templates/lab_08_ib_checklist.md) и принятые [ЛР2](../lab02/lab_02_Епифанова.md), [ЛР5](../lab05/lab_05_Епифанова.md), [ЛР6](../lab06/lab_06_Епифанова.md), [ЛР7](../lab07/lab_07_Епифанова.md). Материалы преподавателя и файлы предыдущих работ не изменялись. Git не использовался.

Проверены localhost:5432/eshop, рабочая роль и владелец postgres, служба postgresql-x64-17 под **LocalSystem**, каталог данных **C:\PostgreSQL_data**, утилиты в **C:\Program Files\PostgreSQL\17\bin**. Свободного места было достаточно для данных, журналов и WAL. Исходные количества: **20000/1000/200000/600000/0/0**. Сохранены 16 индексов, 15 ограничений, 6 политик RLS, роли, ACL и параметры autovacuum orders. PgBouncer повторно запущен с прежней конфигурацией transaction, 10 основных + 5 резервных соединений.

Созданы защищённые копии конфигураций PostgreSQL/PgBouncer и custom-дамп **C:\backup\eshop\lab08\pre_lab8.dump**, **10539680 байт**, 80 записей TOC. SHA-256:

```text
6F43D586F4B01521C967B988D2168B9469FECB0D027493AE9EA0084E4CA4B371
```

Дамп действительно восстановлен в собственной временной eshop_lab8_safety_check. Упорядоченные отпечатки всех шести таблиц и схема совпали; после проверки временная БД удалена. Остальные базы не изменялись. Права каталога копий: текущий пользователь, SYSTEM и администраторы.

Основные команды страховки:

```powershell
$pg = 'C:\Program Files\PostgreSQL\17\bin'
$copy = 'C:\backup\eshop\lab08'
& "$pg\pg_dump.exe" -w -h localhost -U postgres -d eshop -Fc -f "$copy\pre_lab8.dump"
& "$pg\pg_restore.exe" --list "$copy\pre_lab8.dump"
& "$pg\createdb.exe" -w -h localhost -U postgres eshop_lab8_safety_check
& "$pg\pg_restore.exe" -w -h localhost -U postgres -d eshop_lab8_safety_check --exit-on-error "$copy\pre_lab8.dump"
# После сверки данных и схемы — удаление только собственной проверочной БД.
& "$pg\dropdb.exe" -w -h localhost -U postgres eshop_lab8_safety_check
```

| SQL-файл | Назначение |
|---|---|
| [01_pgaudit.sql](sql/01_pgaudit.sql) | Исходная сверка, preload, настройка и проверка аудита, тестовые DML/DDL, выборка событий из журнала |
| [02_tls_checks.sql](sql/02_tls_checks.sql) | SSL, проверка HBA, новые клиентские подключения, административная консоль и совместимость PgBouncer |
| [03_pgcrypto_security.sql](sql/03_pgcrypto_security.sql) | Параметризованное шифрование, проверки до/после маскирования, аналитик, итоговый контроль |

Скрипты выполняются **по именованным блокам, не целиком**: используются разные роли, отдельные подключения и транзакция с секретным параметром. Блоки с `$1` предназначены для клиента с привязкой параметров, а не для текстовой подстановки psql. SQL и оформление подготовлены с помощью ИИ; результаты реально получены на локальном стенде. На устной защите требуется самостоятельно объяснить выполненные действия.

## 2. Часть 1. pgAudit

### 2.1. Совместимая установка

DLL из комплекта PG18 не использовалась. Скачан [пакет pgAudit 17.2 для PG17 Windows x64](https://github.com/pgextwin/pgaudit/releases/tag/v19.0-windows.1) проекта pgextwin; SHA-256 совпала с опубликованной SHA256SUMS.txt:

```text
53BB7945C1AA58B3E708C40D6AE8679290C20260A9E46BAFBA6A3C13FD32EFAE
```

Это неофициальная сборка из исходников [pgaudit/pgaudit](https://github.com/pgaudit/pgaudit), tag 17.2, commit 0ba8e31123ee511850c78ab678de7f7706ba79dd. PACKAGE-INFO указывает MSVC, x64, PG17 и тестирование издателем на 17.12. Статически проверены архитектура, Pg_magic_func и наличие всех 80 импортируемых символов в нашем postgres.exe. Использование сборки и административные действия согласованы в чате. Фактическая совместимость с **17.11** подтверждена успешной загрузкой DLL и созданием расширения.

Подготовлен откат исходного postgresql.auto.conf при ошибке старта. После остановки службы установлены DLL/control/SQL-файлы, сохранён существующий preload и добавлен pgaudit; служба успешно запущена:

```powershell
$package = "$env:TEMP\codex-lab08\pgaudit-package"
Stop-Service postgresql-x64-17
Copy-Item "$package\lib\pgaudit.dll" 'C:\Program Files\PostgreSQL\17\lib\'
Copy-Item "$package\share\extension\pgaudit*" 'C:\Program Files\PostgreSQL\17\share\extension\'
# В действующем postgresql.auto.conf сохранён pg_stat_statements и добавлен pgaudit.
Start-Service postgresql-x64-17
& "$pg\pg_isready.exe" -h localhost -p 5432 -d eshop
```

Действующее значение в файле конфигурации:

```ini
shared_preload_libraries = 'pg_stat_statements,pgaudit'
```

Для SQL-команды ALTER SYSTEM отдельные библиотеки передаются отдельными элементами: `'pg_stat_statements', 'pgaudit'`. В 01_pgaudit.sql предусмотрено формирование такой команды с сохранением уже включённых библиотек; это альтернативный способ настройки, а не обязательный повтор установки.

Создано расширение **pgaudit 17.2**; **pg_stat_statements 1.11** сохранено. Настроены:

```ini
pgaudit.log = 'write,ddl,role'
pgaudit.log_catalog = off
pgaudit.log_relation = on
pgaudit.log_statement_once = off
pgaudit.log_parameter = off
pgaudit.role = 'eshop_auditor'
```

### 2.2. Реальные DML/DDL и журнал

Проверено отсутствие email audit@test.com и audit_test_table. В собственной транзакции вставлен тестовый клиент, обновлён его телефон отдельным параметром, клиент удалён; создана и удалена audit_test_table. После COMMIT тестовых объектов нет. Последовательность customers_id_seq штатно продвинулась с 20000 до **20001** из-за тестовой вставки; вручную назад не сбрасывалась.

Фактические заголовки записей из действующего **C:\PostgreSQL_data\log\postgresql-2026-12-07.log** (текст SQL после имени объекта здесь опущен):

```text
2026-12-07 09:58:20 MSK [5696]: [1-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,1,1,WRITE,INSERT,TABLE,public.customers
2026-12-07 09:58:20 MSK [5696]: [3-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,2,1,WRITE,UPDATE,TABLE,public.customers
2026-12-07 09:58:20 MSK [5696]: [5-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,3,1,WRITE,DELETE,TABLE,public.customers
2026-12-07 09:58:20 MSK [5696]: [9-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,4,1,DDL,CREATE TABLE,TABLE,public.audit_test_table
2026-12-07 09:58:20 MSK [5696]: [12-1] user=postgres,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: SESSION,5,1,DDL,DROP TABLE,TABLE,public.audit_test_table
```

![pgAudit 17.2 и пять видов событий в реальном журнале](screenshots/01_pgaudit.png)

Журнал pgAudit — серверный файл; он не является таблицей audit_log. Последняя осталась пустой. Для отображения ASCII-полей AUDIT в DBeaver журнал читается бинарно с encode(...,'escape'): это исключает ошибку декодирования служебных строк Windows и не меняет поля событий.

### 2.3. Объектный аудит

Создана **eshop_auditor NOLOGIN**, без SUPERUSER, CREATEDB, CREATEROLE, REPLICATION и BYPASSRLS. Ей предоставлен SELECT на customers/orders; pgaudit.role сохранён после reload. Это список объектов для аудита, а не пользователь для входа.

Сессионный аудит WRITE/DDL/ROLE продолжает действовать независимо от объектного. Объектный аудит добавляет READ/SELECT для указанных таблиц. WRITE — изменение данных, DDL — изменение структуры, ROLE — управление ролями/правами, READ — чтение. Поэтому подключение eshop_auditor не означает прекращение аудита всех остальных действий.

## 3. Часть 2. TLS и PgBouncer

### 3.1. Сертификаты и PostgreSQL

До настройки ssl=off, pg_stat_ssl.ssl=false. Без установки OpenSSL средствами .NET CertificateRequest созданы два отдельных самоподписанных сертификата RSA-3072/SHA-256: для PostgreSQL и PgBouncer. В SAN включены localhost, 127.0.0.1 и ::1; назначение — TLS Server Authentication. Сертификат PostgreSQL действует до **2027-12-07 09:49:06+03**. Файлы находятся в **C:\DBA_private\lab8\tls**, закрытые ключи доступны только текущему пользователю, SYSTEM и администраторам; SYSTEM необходим службе LocalSystem.

Безопасная схема использованных команд создания (секретные значения в консоль не выводятся):

```powershell
$rsa = [Security.Cryptography.RSA]::Create(3072)
$req = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
  'CN=localhost', $rsa, [Security.Cryptography.HashAlgorithmName]::SHA256,
  [Security.Cryptography.RSASignaturePadding]::Pkcs1)
$san = [Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
$san.AddDnsName('localhost')
$san.AddIpAddress([Net.IPAddress]::Parse('127.0.0.1'))
$san.AddIpAddress([Net.IPAddress]::IPv6Loopback)
$req.CertificateExtensions.Add($san.Build())
# В фактическом сертификате также заданы BasicConstraints, KeyUsage и Server Authentication.
# PEM сертификата и ключа записаны только в приватный каталог с ограниченным ACL.
```

Действующие параметры:

```ini
ssl = on
ssl_cert_file = 'C:/DBA_private/lab8/tls/postgresql.crt'
ssl_key_file = 'C:/DBA_private/lab8/tls/postgresql.key'
```

В оригинале они названы postmaster-параметрами. На нашем **PostgreSQL 17.11 pg_settings.context=sighup**: TLS применён через pg_reload_conf(), затем создано новое соединение. Дополнительный перезапуск для SSL не потребовался. Оба существующих подключения DBeaver настроены на verify-full с соответствующим доверенным сертификатом.

![Реальное TLS-соединение postgres с eshop в DBeaver](screenshots/02_tls.png)

### 3.2. Обязательное шифрование приложения

Перед общими правилами pg_hba.conf добавлены:

```text
hostssl   eshop app_backend 127.0.0.1/32 scram-sha-256
hostnossl eshop app_backend 127.0.0.1/32 reject
hostssl   eshop app_backend ::1/128 scram-sha-256
hostnossl eshop app_backend ::1/128 reject
```

pg_hba_file_rules и pg_file_settings ошибок не показали. Приложение не может попасть под прежнее общее trust-правило: раньше него совпадают эти четыре строки. Общие правила других локальных ролей сохранены и отмечены ограничением ИБ-чек-листа.

Проверки выполнены новыми psql-соединениями, учётные данные передавались через окружение дочернего процесса без открытых аргументов:

```powershell
& "$pg\psql.exe" -X -w 'host=127.0.0.1 port=5432 dbname=eshop user=app_backend sslmode=require'
& "$pg\psql.exe" -X -w 'host=127.0.0.1 port=5432 dbname=eshop user=app_backend sslmode=verify-full sslrootcert=C:/DBA_private/lab8/tls/postgresql.crt'
& "$pg\psql.exe" -X -w 'host=127.0.0.1 port=5432 dbname=eshop user=app_backend sslmode=disable'
```

| Проверка | Результат |
|---|---|
| :5432, require | Успех, TLSv1.3, TLS_AES_256_GCM_SHA384, 256 бит |
| :5432, verify-full | Успех, проверены доверие и имя/адрес сертификата |
| :5432, disable | Отказ, код выхода psql=2: pg_hba.conf rejects connection ... no encryption |
| :6432, require и verify-full | Успех; клиентский TLSv1.3, тот же шифр |
| :6432, disable | Отказ, код выхода psql=2: FATAL: SSL required |
| IPv6 ::1, require | Успех; 9833 заказа |
| IPv6, host=localhost hostaddr=::1, verify-full | Успех с проверкой DNS-имени localhost |
| IPv6 ::1, disable | Отказ: no encryption |

Отрицательные тесты использовали те же правильные учётные данные: причина отказа — отсутствие TLS. Для literal host=::1 данный libpq сообщил `certificate contains IP address with invalid length 16`; SAN корректно содержит IPv6. Защищённый обход ограничения клиента — соединение с `host=localhost hostaddr=::1 sslmode=verify-full`, проверенное на том же сервере. Рабочие подключения используют localhost или 127.0.0.1.

Require обеспечивает шифрование, но сам по себе не является достаточным подтверждением подлинности сервера. Для этого в работе отдельно проверен verify-full с явно доверенным сертификатом и совпадающим SAN.


Дополнительно проверены все шесть LOGIN-ролей: подключение к eshop по TLS успешно для postgres, analyst_ivanova, analyst_petrov, manager_smirnov, repl_user и app_backend. Однако у первых пяти обычные SQL-подключения попадают под исходное **trust**, поэтому этот успех не подтверждает знание пароля. У всех шести ролей есть непустой SCRAM-verifier; его наличие также не доказывает доступность правильного пароля.

Безопасная полная замена общих trust на SCRAM не выполнена: доступных учётных данных postgres и manager_smirnov нет, отсутствие файла подтверждено пользователем. Сохранение рабочего доступа согласовано; pg_hba.conf не изменён, пароли не сбрасывались. Иначе могли бы перестать работать администрирование и резервное копирование. Для app_backend с корректным паролем получен exit=0 на обоих портах; с заведомо неправильным — exit=2: на 5432 `password authentication failed`, на 6432 `SASL authentication failed`. Существующие учётные данные repl_user отдельно проверены через SCRAM/TLS командой протокола IDENTIFY_SYSTEM, доступ pg_dump сохранён.

![Реальные положительные и отрицательные TLS-тесты на обоих портах](screenshots/07_tls_negative_test.png)

На кадре использован **один и тот же корректный пароль** во всех четырёх подключениях. Отказы sslmode=disable связаны с отсутствием TLS; отдельные тесты неверного пароля описаны выше и с ними не смешиваются.
### 3.3. Оба участка PgBouncer

Сохранены transaction, max_client_conn=200, default_pool_size=10, min_pool_size=2, reserve_pool_size=5, reserve_pool_timeout=5 и SCRAM. Безопасное дополнение рабочего pgbouncer.ini:

```ini
server_tls_sslmode = verify-full
server_tls_ca_file = C:/DBA_private/lab8/tls/postgresql.crt
client_tls_sslmode = require
client_tls_cert_file = C:/DBA_private/lab8/tls/pgbouncer.crt
client_tls_key_file = C:/DBA_private/lab8/tls/pgbouncer.key
client_tls_ca_file = C:/DBA_private/lab8/tls/pgbouncer.crt
```

На Windows для запуска TLS-контекста потребовалось явно задать также client_tls_ca_file. Это не включает обязательную клиентскую сертификатную аутентификацию: вход остаётся SCRAM. После настройки выполнены RELOAD и RECONNECT eshop, старые серверные соединения заменены.

| Роль/маршрут | Доступно orders | pending | processing |
|---|---:|---:|---:|
| postgres, напрямую :5432 | 200000 | 3922 | 5911 |
| app_backend, напрямую :5432 | 9833 | 3922 | 5911 |
| app_backend, через :6432 | 9833 | 3922 | 5911 |

Для клиентского участка :6432 psql `\conninfo` сообщил TLSv1.3/TLS_AES_256_GCM_SHA384. Для серверного участка pg_stat_ssl показал true и тот же протокол/шифр; SHOW SERVERS также сообщил TLS для backend PID 17184. SHOW CLIENTS подтвердил TLS административного подключения, SHOW POOLS — eshop/app_backend, transaction. Административная консоль доступна через TLS. Таким образом, проверены оба участка; один pg_stat_ssl этого не доказывал бы.

![PgBouncer, серверный TLS и сохранённая RLS-видимость](screenshots/03_pgbouncer_tls.png)

PgBouncer работает фоновым процессом, не службой с автозапуском. После перезагрузки Windows его нужно снова запустить; команда запуска:

```powershell
Start-Process 'C:\pgbouncer\pgbouncer.exe' 'C:\pgbouncer\pgbouncer.ini' -WorkingDirectory 'C:\pgbouncer' -WindowStyle Hidden
```

## 4. Часть 3. pgcrypto

Создано расширение **pgcrypto 1.3**, добавлен **customers.phone_encrypted BYTEA**. До эксперимента: 20000 клиентов, 20000 NULL-телефонов, заполненных — 0. Поэтому применена точная учебная формула `'+7-900-' || lpad((id % 10000000)::text,7,'0')`; иных существующих телефонов не заменяли.

### 4.1. Защита ключа и транзакция

Ключ создан CSPRNG: **32 случайных байта**, в SQL передавалось его представление Base64. Это не демонстрационный literal преподавателя. Основной DPAPI-контейнер находится в **C:\DBA_private\lab8\keys\phone_key.dpapi**, резервный — в защищённом **C:\backup\eshop\lab08\key_recovery**. Восстановление контейнера под текущим профилем Windows проверено сравнением исходного и восстановленного ключа. Резервный контейнер DPAPI CurrentUser **не обеспечивает независимое восстановление без исходного профиля и соответствующих ключей Windows**; копия самого контейнера не заменяет резервирование профиля. Независимый KMS/HSM не применялся.

Параметр DPAPI для восстановления контейнера — CurrentUser, дополнительная entropy — UTF-8 строка `DBA_labs/eshop/phone/v1` (это несекретные метаданные). После Unprotect 32 байта преобразуются в Base64 и передаются только в память параметризованного клиента; не следует выводить их в консоль.

Использована штатная libpq.dll через **PQexecParams**: текст запроса с `$1` и значение параметра передавались отдельно, по TLS verify-full. В командах shell, истории psql/DBeaver, SQL-литералах и постоянных GUC ключ не размещался. В секретной транзакции заданы log_parameter_max_length=0, log_parameter_max_length_on_error=0, pgaudit.log_parameter=off. Аудит оставался включён: write,ddl,role. log_statement=none, log_duration=off, выборочное журналирование длительности было выключено. После COMMIT локальные изменения параметров завершились; общий порог медленных запросов остался **500 мс**.

Транзакция последовательно заполнила отсутствующие телефоны, выполнила pgp_sym_encrypt с **cipher-algo=aes256**, проверила совпадения, замаскировала phone и повторно проверила расшифровку. При ошибке до COMMIT предусматривался ROLLBACK. Запрос шифрует только строки без ciphertext и с phone<>'***'; маска повторно не шифруется.

### 4.2. Воспроизводимый параметризованный вызов

Ниже — самодостаточный пример для **PowerShell 7 из папки lab8** с использованием той же штатной libpq.dll. Код не шифрует телефоны заново: он читает блок review_decryption из существующего SQL-файла и проверяет все 20000 ciphertext в READ ONLY. Для первоначального шифрования использовался такой же PQexecParams с блоком encrypt; повторять его для сохранённых масок не требуется.

Соединение использует verify-full. Ключ восстанавливается из DPAPI в памяти, значение передаётся отдельным указателем, а текст запроса сохраняет $1. После проверки ожидается true; при ошибке открытая транзакция откатывается, соединение и нативные буферы освобождаются. Аудит остаётся включённым, локальные ограничения вывода параметров завершаются вместе с транзакцией.
```powershell
$ErrorActionPreference='Stop'
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class LabPg {
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr LoadLibraryEx(string p,IntPtr h,uint flags);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr PQconnectdb([MarshalAs(UnmanagedType.LPUTF8Str)]string s);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern int PQstatus(IntPtr c);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern int PQsslInUse(IntPtr c);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr PQerrorMessage(IntPtr c);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr PQexecParams(IntPtr c,[MarshalAs(UnmanagedType.LPUTF8Str)]string sql,int n,IntPtr types,[In]IntPtr[] values,IntPtr lengths,IntPtr formats,int format);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern int PQresultStatus(IntPtr r);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr PQresultErrorMessage(IntPtr r);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr PQgetvalue(IntPtr r,int row,int col);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern void PQclear(IntPtr r);
 [DllImport("libpq.dll",CallingConvention=CallingConvention.Cdecl)] public static extern void PQfinish(IntPtr c);
}
'@
if([LabPg]::LoadLibraryEx('C:\Program Files\PostgreSQL\17\bin\libpq.dll',[IntPtr]::Zero,8) -eq [IntPtr]::Zero){throw 'libpq load failed'}
function Invoke-LabPg([string]$sql,[string]$parameter=$null){
 $p=[IntPtr]::Zero;$result=[IntPtr]::Zero;$n=0;$values=[IntPtr[]]@()
 try {
  if($null -ne $parameter -and $parameter -ne ''){
   $p=[Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($parameter)
   $n=1;$values=[IntPtr[]]@($p)
  }
  $result=[LabPg]::PQexecParams($conn,$sql,$n,[IntPtr]::Zero,$values,[IntPtr]::Zero,[IntPtr]::Zero,0)
  if($result -eq [IntPtr]::Zero){throw 'No query result'}
  $status=[LabPg]::PQresultStatus($result)
  if($status -notin @(1,2)){throw [Runtime.InteropServices.Marshal]::PtrToStringUTF8([LabPg]::PQresultErrorMessage($result))}
  if($status -eq 2){[Runtime.InteropServices.Marshal]::PtrToStringUTF8([LabPg]::PQgetvalue($result,0,0))}
 } finally {
  if($result -ne [IntPtr]::Zero){[LabPg]::PQclear($result)}
  if($p -ne [IntPtr]::Zero){
   for($i=0;$i -lt [Text.Encoding]::UTF8.GetByteCount($parameter);$i++){[Runtime.InteropServices.Marshal]::WriteByte($p,$i,0)}
   [Runtime.InteropServices.Marshal]::FreeCoTaskMem($p)
  }
 }
}
$conn=[IntPtr]::Zero;$tx=$false;$raw=$null;$key=$null
try {
 $conn=[LabPg]::PQconnectdb('host=127.0.0.1 port=5432 dbname=eshop user=postgres sslmode=verify-full sslrootcert=C:/DBA_private/lab8/tls/postgresql.crt connect_timeout=5 application_name=lab08_reproduction')
 if([LabPg]::PQstatus($conn) -ne 0){throw [Runtime.InteropServices.Marshal]::PtrToStringUTF8([LabPg]::PQerrorMessage($conn))}
 if([LabPg]::PQsslInUse($conn) -ne 1){throw 'TLS is required'}
 $raw=[Security.Cryptography.ProtectedData]::Unprotect(
  [IO.File]::ReadAllBytes('C:\DBA_private\lab8\keys\phone_key.dpapi'),
  [Text.Encoding]::UTF8.GetBytes('DBA_labs/eshop/phone/v1'),
  [Security.Cryptography.DataProtectionScope]::CurrentUser)
 if($raw.Length -ne 32){throw 'Unexpected key length'}
 $key=[Convert]::ToBase64String($raw)
 Invoke-LabPg 'BEGIN READ ONLY;';$tx=$true
 foreach($s in @('SET LOCAL log_parameter_max_length=0;',
  'SET LOCAL log_parameter_max_length_on_error=0;',
  'SET LOCAL pgaudit.log_parameter=off;')){Invoke-LabPg $s}
 $text=[IO.File]::ReadAllText((Join-Path $PWD 'sql\03_pgcrypto_security.sql'))
 $q=[regex]::Match($text,'(?s)-- BEGIN review_decryption\s*(.*?)\s*-- END review_decryption').Groups[1].Value
 if(!$q){throw 'SQL block not found'}
 $verified=Invoke-LabPg $q $key  # PQexecParams: значение отдельно от текста SQL.
 if($verified -ne 't'){throw 'Decryption/count/masking verification failed'}
 Invoke-LabPg 'COMMIT;';$tx=$false
 'VERIFIED: 20000 ciphertext, 20000 masks, 20000 matching decryptions'
} catch {
 if($tx){Invoke-LabPg 'ROLLBACK;'}
 throw
} finally {
 if($null -ne $raw){[Array]::Clear($raw)};$key=$null
 if($conn -ne [IntPtr]::Zero){[LabPg]::PQfinish($conn)}
}

```

Фактический результат проверочного запуска: 
```text
VERIFIED: 20000 ciphertext, 20000 masks, 20000 matching decryptions
```

### 4.3. Фактические результаты

| Показатель | До маскирования | После маскирования |
|---|---:|---:|
| Клиентов | 20000 | 20000 |
| Заполнено phone_encrypted | 20000 | 20000 |
| Точное совпадение расшифровки с открытым phone | 20000 | Не сравнивается с маской |
| phone='***' | 0 | 20000 |
| Открытых телефонов | 20000 | 0 |
| Расшифровка совпала с исходной учебной формулой | Проверено точным сравнением с phone | 20000 |

Размер каждого ciphertext — **80 байт**. Контрольные строки фактического вывода:

```text
LOGGING_GUARD=none|0|0|off|write,ddl,role
BEFORE_MASK: total|encrypted|unmasked|exact_matches
20000|20000|20000|20000
AFTER_MASK: total|encrypted|masked|open_phones|decrypted_formula_matches
20000|20000|20000|0|20000
```

### Проверка отсутствия утечки рабочего ключа

Проверены доступные источники, включая предыдущие файлы PostgreSQL и результаты повторного параметризованного вызова:

| Источник | Объём проверки | Совпадений ключа | Не прочитано |
|---|---|---:|---:|
| PostgreSQL | 3 файла: postgresql-2026-12-03.log, postgresql-2026-12-04.log, postgresql-2026-12-07.log | 0 | 0 |
| PgBouncer | pgbouncer.log | 0 | 0 |
| Временные файлы клиента | 51 файл в каталогах codex-lab08 и codex-lab08-review вне проекта | 0 | 0 |
| История PowerShell | ConsoleHost_history.txt | 0 | 0 |
| DBeaver | 27 SQL-файлов и журналов рабочего пространства | 0 | 0 |
| pg_stat_statements | Тексты запросов базы eshop, проверенные параметризованным поиском | 0 | 0 |

Для файлов искались исходные 32 байта ключа, его Base64 в UTF-8/UTF-16LE/UTF-16BE и шестнадцатеричное представление. Ключ восстанавливался только в памяти; в вывод попали лишь источники и счётчики. В pg_stat_statements использовался безопасный параметр в транзакции с отключённым выводом его значения. Совпадений нет, ротация ключа не требовалась и не выполнялась.

Это проверка конкретного рабочего ключа в перечисленных доступных источниках, **не гарантия отсутствия любых секретов во всех возможных журналах**, памяти, недоступных/удалённых файлах и внешних системах. Открытые телефоны и значение ключа в доказательства не выведены.

![Зашифрованные и замаскированные телефоны: агрегатная проверка](screenshots/04_encryption.png)

Маскирование относится к текущим строкам таблицы. Старые версии страниц, WAL и прежние копии могут содержать ранее записанные значения; гарантированное уничтожение всех копий не заявляется. ФИО/email и диск целиком этой операцией не шифровались.

### 4.4. Доступ аналитика

Использовано **прямое** подключение analyst_ivanova по TLS: session_user=current_user=analyst_ivanova, без SET ROLE под postgres.

| Проверка | Результат |
|---|---|
| Новый сеанс без app.current_region | 0 видимых клиентов |
| SET LOCAL app.current_region='MSK' | 1007 клиентов; все MSK, все с phone='***' и ciphertext |
| Тип и длина ciphertext | BYTEA, 80 байт; показаны только короткие префиксы байтов |
| Чтение файла ключа через pg_read_binary_file | ERROR 42501: permission denied for function pg_read_binary_file |

После COMMIT локальный региональный контекст завершился, сеанс закрыт. Права аналитика не расширялись; ключ не хранится в объектах БД.

## 5. Часть 4. ИБ-чек-лист и копии

Заполнен [ib_checklist.md](ib_checklist.md): все шесть разделов оригинального шаблона и дополнительные критерии задания. Два поля даты сохранены, поскольку оба предусмотрены оригинальным шаблоном. Отрицательные и частичные статусы отражают реальное состояние. Общие trust, отсутствие независимого годового архива и организационных документов остаются ограничениями; защита доступа к журналам исправлена. Политика ротации не менялась: 1 сутки/10 МиБ, log_truncate_on_rotation=off.

### Защита журналов

Перед изменением сохранены действующий pg_hba.conf и исходные SDDL каталога/файлов в **C:\backup\eshop\lab08\review_security**. Только для C:\PostgreSQL_data\log и трёх существующих журналов отключено наследование широких разрешений. Новый ACL: **SYSTEM — FullControl, Administrators — FullControl, Татьяна — ReadAndExecute**. Общие группы Users/Authenticated Users удалены из разрешений; необходимые права службы LocalSystem и чтение авторизованным пользователем сохранены. Права остального PGDATA не изменялись. Новые файлы наследуют ограниченный ACL каталога.

После изменения PostgreSQL продолжил запись; SELECT аналитика создал новый реальный фрагмент (текст SQL после объекта опущен):

```text
2026-12-07 12:14:50 MSK [13072]: [2-1] user=analyst_ivanova,db=eshop,app=lab08_security,client=127.0.0.1 LOG:  AUDIT: OBJECT,2,1,READ,SELECT,TABLE,public.customers
```

При необходимости исходные ACL восстанавливаются администратором из сохранённого снимка:

```powershell
Import-Clixml 'C:\backup\eshop\lab08\review_security\log_acl_before.clixml' | ForEach-Object {
  $acl = Get-Acl -LiteralPath $_.Path
  $acl.SetSecurityDescriptorSddlForm($_.Sddl)
  Set-Acl -LiteralPath $_.Path -AclObject $acl
}
```

Отдельная инфраструктура годового архивирования не создавалась. Ограничение ACL защищает доступ к файлам, но само по себе не является независимым неизменяемым архивом аудита.

Создана одна зашифрованная копия **C:\backup\eshop\lab08\pre_lab8.dump.aesgcm**, **10539732 байта**: AES-256-GCM, отдельный случайный ключ, 12-байтовый nonce и 16-байтовый тег. После расшифровки в памяти SHA-256 точно совпала с проверенным исходным custom-дампом. Ключ копии защищён DPAPI отдельно от ciphertext; восстановление из резервного контейнера также проверено. Все прежние резервные копии сохранены; их поголовное шифрование не заявляется.

Формат файла для восстановления: ASCII-заголовок `ESHOP-LAB08-AES256GCM-v1` (24 байта), nonce (12), тег (16), затем ciphertext. Заголовок используется как AAD. Ключ — `C:\DBA_private\lab8\keys\backup_key.dpapi`, его резервный контейнер — в key_recovery; DPAPI CurrentUser и UTF-8 entropy `DBA_labs/eshop/backup/v1`. После проверки тега расшифрованный поток должен иметь SHA-256 исходного дампа из раздела 1. Восстановление без исходного профиля Windows этой схемой не обеспечивается.

## 6. Самостоятельная работа

### 6.1. SELECT аналитика оставляет след

Объектный аудит SELECT customers подтверждён прямым сеансом аналитика. Реальный фрагмент (после имени таблицы длинный текст SQL опущен):

```text
2026-12-07 10:07:25 MSK [6504]: [2-1] user=analyst_ivanova,db=eshop,app=lab08_parameterized,client=127.0.0.1 LOG:  AUDIT: OBJECT,2,1,READ,SELECT,TABLE,public.customers
```

Поля показывают именно OBJECT/READ/SELECT, объект public.customers и вошедшего analyst_ivanova. RLS продолжает ограничивать строки, аудит не заменяет проверку прав.

![Фактический объектный аудит SELECT аналитика](screenshots/05_analyst_audit.png)

### 6.2. Уровень защищённости и организационные меры

В учебном оригинале ожидается **третий уровень**. Юридически ФИО/email/телефон сами по себе не определяют уровень: нужны категория ПДн, число субъектов и актуальные угрозы. Для модели с иными ПДн менее 100000 клиентов, не являющихся сотрудниками, п. 11(б) ПП РФ №1119 предусматривает 3-й уровень при угрозах 2-го типа; п. 12(б) — 4-й при угрозах 3-го типа. Модель угроз для нашего стенда не утверждалась, поэтому универсальный вывод «эти поля всегда означают УЗ-3» неверен. [Текст ПП РФ №1119](https://www.consultant.ru/document/cons_doc_LAW_137356/8c86cf6357879e861790a8a7ca8bea4227d56c72/).

Для реальной обработки необходимы: правовое основание по ст. 6, ответственный и локальные акты, перечень допущенных лиц, оценка угроз/вреда, меры защиты и их контроль, порядок реагирования на инциденты и применимые требования локализации по ст. 18. Согласие требуется там, где именно оно является основанием обработки, а не автоматически вместо всех других оснований. Реальные согласия, приказы и местонахождение оборудования не выдумывались: набор учебный и синтетический. [Действующий 152-ФЗ](https://www.consultant.ru/document/cons_doc_LAW_61801/).

Хранение любого журнала ровно один год не является универсальной нормой 152-ФЗ. В оригинале это учебный критерий; фактический срок для оператора устанавливают с учётом применимых норм, целей, угроз и регламентов. В этой работе годовой архив не настроен и отмечен как невыполненный критерий ИБ, а не как выполненная техническая мера.

### 6.3. Если ключ скомпрометирован

1. Ограничить доступ к ключу и затронутым данным, зафиксировать инцидент и сохранить журналы; определить масштаб и каналы утечки.
2. Создать новый случайный ключ с новой версией. В доверенном процессе расшифровать старым и зашифровать новым ключом через защищённые параметры; не выгружать открытые данные в журналы/файлы.
3. Проверить количество строк, точность расшифровки и целостность, затем переключить приложение на новую версию. При ошибке не завершать миграцию.
4. Обновить выдачу ключей, права и резервные копии. Старый ключ отозвать для обычного использования; если он нужен старым копиям, хранить отдельно с контролируемым доступом до завершения их жизненного цикла.
5. Выполнить организационный порядок реагирования и применимые уведомления уполномоченному органу/субъектам по фактическим обстоятельствам, провести расследование и устранить причину.

Смена ключа защищает дальнейшее хранение, но не возвращает уже скопированные открытые данные и не обезвреживает ciphertext, который злоумышленник получил вместе со старым ключом. Реальная ротация основного ключа в работе не требовалась и не выполнялась.

## 7. Краткие ответы на контрольные вопросы лекции

| Вопрос | Ответ |
|---|---|
| Почему log_statement=all опасен? | Может записать SQL-литералы с секретами и создать избыточный журнал. Нужны привязка параметров, ограничение их логирования и целевой аудит |
| Сессионный и объектный аудит | Первый выбирает классы операций, второй — доступ к объектам через роль-монитор; они могут действовать одновременно |
| Какие классы для ПДн? | WRITE/DDL/ROLE для изменений и полномочий, READ на чувствительных таблицах для контроля чтения |
| Почему hostssl надёжнее host? | host допускает оба транспорта; приоритетный hostssl вместе с hostnossl reject запрещает plaintext |
| Диск и колонка | Шифрование диска защищает носитель; колонка — отдельное поле в таблице/дампе. TLS отдельно защищает передачу |
| Где ключ? | Вне БД и сдаваемого проекта, с разграничением доступа и проверенной резервной копией; в работе — DPAPI |
| Какие ПДн в eshop? | В учебной модели — имя, email, телефон; необходимы правовое основание и меры по условиям обработки, а не только включение расширений |
| Что делать при подозрении на утечку? | Зафиксировать обстоятельства, сохранить доказательства, сообщить DBA и ответственному за ИБ; действовать по согласованному порядку реагирования |

## 8. Итоговое состояние и вывод

| Таблица | Строк |
|---|---:|
| customers | 20000 |
| products | 1000 |
| orders | 200000 |
| order_items | 600000 |
| audit_log | 0 |
| price_history | 0 |

Статусы сохранены: delivered=170033, cancelled=10098, shipped=10036, processing=5911, pending=3922. Все 16 индексов valid/ready, все 15 ограничений валидны, шесть прежних политик RLS и членство ролей сохранены. Схема отличается только требуемыми расширениями, столбцом phone_encrypted и двумя SELECT для аудитора. Отпечатки остальных пяти таблиц совпали с исходными; в customers выполнены предусмотренные изменения телефонов. Настройки orders: vacuum_scale_factor=0.01, analyze_scale_factor=0.005. Контроль отпечатков всех шести таблиц по снимку перед точечными изменениями подтвердил сохранность данных, включая прежние ciphertext; схема, права и роли также совпали.

Журналирование сохранено: logging_collector=on, log_min_duration_statement=500ms, log_lock_waits=on и прежний log_line_prefix. WAL-архивирование работает: на контрольном замере archived_count=113, failed_count=0, последний WAL 000000010000000000000075, last_archived_time=2026-12-07 10:32:16.604544+03. Тестовых клиентов/таблиц, зависших транзакций и ожиданий Lock нет. PgBouncer работает в transaction; прямое и пуловое подключения используют TLS и сохраняют RLS.

![Итоговый DBeaver: postgres, дерево шести таблиц и количества](screenshots/06_final_eshop_state.png)

Первые шесть кадров — настоящие окна DBeaver, дополнительный седьмой — окно PowerShell с фактическим выводом psql. Сертификаты, ключи, рабочие конфигурации, DLL, большие журналы и копии в сдаваемую папку не включены.

**Вывод.** Настроены структурированный аудит, объектный контроль чтения, обязательный TLS для приложения и шифрование телефонов с проверкой обратного преобразования. Подтверждена совместимость PgBouncer и сохранность учебной базы. ИБ-чек-лист отделяет работающие технические меры от непроверенных организационных условий. Подготовительные условия [ЛР9](https://github.com/sayr777/dba/blob/main/labs/lab_09/lab_09.md) по существующей базе и ролям сохранены.

## 9. Оригинальный чек-лист «работа зачтена»

- [x] pgaudit установлен; строки с AUDIT появляются в логе после INSERT/DDL.
- [x] ssl=on; pg_stat_ssl показывает ssl=true для текущего соединения.
- [x] pgcrypto установлен; phone_encrypted заполнен зашифрованными значениями.
- [x] Расшифровка работает: pgp_sym_decrypt возвращает исходный телефон.
- [x] ib_checklist.md заполнен.

Дополнительно выполнены все три самостоятельных задания, отрицательные TLS-тесты и проверка обоих участков PgBouncer. 
