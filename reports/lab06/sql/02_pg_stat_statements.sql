-- ЛР6. Q1–Q3 из оригинала. Пять полных выполнений каждого блока.
-- Только в eshop под postgres. preload — после проверки текущего списка библиотек.

-- BEGIN preload
-- 1. Проверить работающий список и записи конфигурации. Этот блок ничего не изменяет.
SELECT name,setting,pending_restart FROM pg_settings WHERE name='shared_preload_libraries';
SELECT sourcefile,sourceline,setting,applied,error FROM pg_file_settings
WHERE name='shared_preload_libraries' ORDER BY seqno;
-- 2. Если библиотека уже подключена, изменение и перезапуск не нужны.
-- При pending_restart, ошибках или расхождении файлов с работающим списком сначала
-- согласовать неприменённые настройки; не заменять их списком из старого SHOW.
-- 3. Только при отсутствии библиотеки подготовить команду, сохранив весь текущий список.
-- Результат ниже — текст для проверки, а не автоматическое выполнение ALTER SYSTEM.
-- Каждая библиотека — отдельный элемент SQL-списка, например 'pgaudit', 'pg_stat_statements'.
WITH config AS (
 SELECT setting FROM pg_settings WHERE name='shared_preload_libraries' AND NOT pending_restart
), libraries AS (
 -- Учитываются также имена в двойных кавычках и запятые внутри таких имён.
 SELECT CASE WHEN left(part[1],1)='"'
             THEN replace(substr(part[1],2,length(part[1])-2),'""','"')
             ELSE part[1] END AS library,position
 FROM config CROSS JOIN LATERAL
 regexp_matches(setting,'("(?:[^"]|"")*"|[^,[:space:]]+)','g')
 WITH ORDINALITY AS parsed(part,position)
), requested AS (
 SELECT library,position FROM libraries
 UNION ALL SELECT 'pg_stat_statements',coalesce(max(position),0)+1 FROM libraries
)
SELECT format('ALTER SYSTEM SET shared_preload_libraries = %s;',
 string_agg(format('%L',library),', ' ORDER BY position)) AS command_to_review
FROM requested
HAVING EXISTS(SELECT 1 FROM config)
 AND NOT EXISTS(SELECT 1 FROM libraries WHERE library='pg_stat_statements');
-- 4. Перед применением проверенной команды сохранить postgresql.conf и postgresql.auto.conf.
-- Выполнять ALTER SYSTEM отдельно, вне транзакции; не удалять остальные библиотеки.
-- Затем перечитать конфигурацию (SELECT pg_reload_conf()), проверить ошибки и
-- безопасно перезапустить службу. После перезапуска повторить проверку списка и расширения.
-- END preload

-- BEGIN extension
SELECT pg_postmaster_start_time() AS server_started,current_setting('shared_preload_libraries') AS preload_now;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;
SELECT count(*) FROM pg_stat_statements;
SELECT extname,extversion FROM pg_extension WHERE extname='pg_stat_statements';
SELECT oid::regprocedure FROM pg_proc WHERE proname='pg_stat_statements_reset';
-- END extension

-- BEGIN reset_scoped
-- Только статистика postgres в eshop; другие БД и пользователи не сбрасываются.
SELECT pg_stat_statements_reset((SELECT oid FROM pg_roles WHERE rolname=current_user),
 (SELECT oid FROM pg_database WHERE datname=current_database()),0);
-- END reset_scoped

-- BEGIN top_queries
SELECT queryid,
 CASE WHEN query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%' THEN 'Q1'
      WHEN query LIKE 'SELECT * FROM orders WHERE status%' THEN 'Q2' ELSE 'Q3' END AS label,
 left(regexp_replace(query,'\s+',' ','g'),60) AS query_preview,calls,
 round(total_exec_time::numeric,3) AS total_ms,round(mean_exec_time::numeric,3) AS mean_ms,
 round(stddev_exec_time::numeric,3) AS stddev_ms,shared_blks_hit,shared_blks_read,
 round((shared_blks_hit+shared_blks_read)::numeric/NULLIF(calls,0),2) AS pages_per_call,
 round((stddev_exec_time/NULLIF(mean_exec_time,0))::numeric,4) AS cv
FROM pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user) AND toplevel
 AND query NOT ILIKE '%pg_stat%' AND query NOT ILIKE '%pg_catalog%'
 AND (query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%'
   OR query LIKE 'SELECT * FROM orders WHERE status%'
   OR query LIKE 'SELECT p.name, SUM(oi.quantity) AS total_sold%')
ORDER BY total_exec_time DESC LIMIT 10;
-- END top_queries

-- BEGIN concurrent_clients
SELECT pid,application_name,state,wait_event_type,wait_event,left(query,80) AS preview
FROM pg_stat_activity WHERE backend_type='client backend' AND pid<>pg_backend_pid()
 AND state='active';
-- END concurrent_clients

-- BEGIN parameter_probe
-- Та же форма Q2, другое значение параметра; отдельный опыт после основного замера.
SELECT * FROM orders WHERE status='delivered' ORDER BY created_at;
-- END parameter_probe

-- BEGIN q1
SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM   customers c
LEFT   JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name
ORDER  BY revenue DESC NULLS LAST;
-- END q1

-- BEGIN q2
SELECT * FROM orders WHERE status = 'pending' ORDER BY created_at;
-- END q2

-- BEGIN q3
SELECT p.name, SUM(oi.quantity) AS total_sold
FROM   products p
JOIN   order_items oi ON oi.product_id = p.id
GROUP  BY p.id, p.name
ORDER  BY total_sold DESC;
-- END q3

-- BEGIN screen_stats
-- Компактный показ того же среза нагрузки в DBeaver.
SELECT
 CASE WHEN query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%' THEN 'Q1'
      WHEN query LIKE 'SELECT * FROM orders WHERE status%' THEN 'Q2' ELSE 'Q3' END AS label,
 calls,
 round(mean_exec_time::numeric,3) AS mean_ms,
 round(stddev_exec_time::numeric,3) AS stddev_ms,shared_blks_hit,shared_blks_read,
 round((shared_blks_hit+shared_blks_read)::numeric/NULLIF(calls,0),2) AS pages_per_call,
 round((stddev_exec_time/NULLIF(mean_exec_time,0))::numeric,4) AS cv
FROM pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user) AND toplevel
 AND query NOT ILIKE '%pg_stat%' AND query NOT ILIKE '%pg_catalog%'
 AND (query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%'
   OR query LIKE 'SELECT * FROM orders WHERE status%'
   OR query LIKE 'SELECT p.name, SUM(oi.quantity) AS total_sold%')
ORDER BY total_exec_time DESC LIMIT 10;
-- END screen_stats
