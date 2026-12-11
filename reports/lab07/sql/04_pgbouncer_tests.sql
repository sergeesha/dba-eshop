-- ЛР7. PgBouncer: клиентские проверки под app_backend, мониторинг под postgres.
-- BEGIN auth_format
SELECT rolname,CASE WHEN rolpassword LIKE 'SCRAM-SHA-256$%' THEN 'SCRAM-SHA-256'
 WHEN rolpassword LIKE 'md5%' THEN 'md5' ELSE 'other' END AS password_format
FROM pg_authid WHERE rolname='app_backend';
-- END auth_format
-- BEGIN export_scram
-- Только направить в защищённый userlist вне проекта, не выводить хэш в отчёт/скриншот.
SELECT format('"%s" "%s"',rolname,rolpassword) FROM pg_authid WHERE rolname='app_backend';
-- END export_scram
-- BEGIN counts
SELECT current_database(),current_user,pg_backend_pid(),count(*) AS visible_orders FROM orders;
SELECT status,count(*) FROM orders GROUP BY status ORDER BY status;
-- END counts
-- BEGIN bench
SELECT count(*) FROM orders WHERE status='pending';
-- END bench
-- BEGIN backends
SELECT clock_timestamp(),count(*) AS app_backends,
 count(*) FILTER(WHERE state='active') AS active,
 count(*) FILTER(WHERE state='idle in transaction') AS idle_in_transaction
FROM pg_stat_activity WHERE usename='app_backend' AND datname='eshop';
SELECT pid,application_name,client_addr,client_port,state,xact_start,wait_event_type,wait_event
FROM pg_stat_activity WHERE usename='app_backend' AND datname='eshop' ORDER BY pid;
-- END backends
-- BEGIN capacity
SHOW max_connections;
SELECT count(*) AS clients_now FROM pg_stat_activity WHERE backend_type='client backend';
-- END capacity
-- BEGIN admin
-- psql: виртуальная БД pgbouncer, порт 6432, пользователь pgbouncer_admin.
SHOW VERSION;
SHOW CONFIG;
SHOW POOLS;
SHOW CLIENTS;
SHOW SERVERS;
SHOW STATS;
-- END admin
-- BEGIN pid_settings
-- PID и SHOW относятся к одному backend, закреплённому явной транзакцией.
BEGIN;
SELECT pg_backend_pid(),current_setting('work_mem') AS work_mem;
SHOW work_mem;
COMMIT;
-- END pid_settings
-- BEGIN set_memory
BEGIN;
SET work_mem='64MB';
SELECT pg_backend_pid(),current_setting('work_mem') AS work_mem;
SHOW work_mem;
COMMIT;
-- END set_memory
-- BEGIN prepare
BEGIN;
PREPARE q(int) AS SELECT id,status FROM orders WHERE id=$1;
SELECT pg_backend_pid();
SELECT name,parameter_types FROM pg_prepared_statements WHERE name='q';
COMMIT;
-- END prepare
-- BEGIN hold
BEGIN;
SELECT pg_backend_pid();
-- END hold
-- BEGIN execute
-- В transaction mode клиент 2 удерживает backend, на котором клиент 1 выполнил PREPARE.
-- В session mode у каждого клиента остаётся собственный backend.
-- При ожидаемой ошибке 26000 выполнить блок rollback, не COMMIT.
-- При успехе выполнить блок release; затем завершить удерживающую транзакцию клиента 2.
BEGIN;
SELECT pg_backend_pid();
EXECUTE q(1);
-- END execute
-- BEGIN release
COMMIT;
-- END release
-- BEGIN rollback
ROLLBACK;
-- END rollback
-- BEGIN cleanup
-- RESET/DEALLOCATE и контроль PID выполняются на одном backend.
BEGIN;
RESET ALL;
DEALLOCATE ALL;
SELECT pg_backend_pid(),current_setting('work_mem') AS work_mem;
COMMIT;
-- END cleanup
-- BEGIN prepared_state
BEGIN;
SELECT pg_backend_pid();
SELECT name,parameter_types FROM pg_prepared_statements ORDER BY name;
COMMIT;
-- END prepared_state
-- BEGIN reconnect
-- Только собственный учебный пул после закрытия клиентов.
RECONNECT eshop;
-- END reconnect
-- BEGIN pause_pool
PAUSE eshop;
-- END pause_pool
-- BEGIN resume_pool
RESUME eshop;
-- END resume_pool
-- BEGIN screen_count
SELECT current_user,count(*) AS visible_orders FROM orders;
-- END screen_count
