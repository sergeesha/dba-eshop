-- ЛР4. Выполнять отдельные отмеченные блоки, НЕ весь файл вслепую.
-- DROP/DELETE ниже разрешены только после проверенной страховочной копии.
-- PostgreSQL 17, роль postgres. Команды createdb/dropdb/pg_restore — PowerShell.

-- BEGIN selective_drop
BEGIN;
SET LOCAL lock_timeout='3s';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
 IF (SELECT count(*) FROM public.orders)<>3 OR (SELECT count(*) FROM public.order_items)<>4 THEN
  RAISE EXCEPTION 'Исходное состояние изменилось'; END IF;
END $$;
DROP TABLE public.order_items;
COMMIT;
SELECT current_database(),clock_timestamp(),to_regclass('public.order_items') AS table_after_drop;
-- END selective_drop

-- BEGIN selective_check
SELECT current_database() AS database_name,
 (SELECT count(*) FROM public.order_items) AS item_rows,
 (SELECT count(*) FROM pg_constraint WHERE conrelid='public.order_items'::regclass AND contype='p') AS pk,
 (SELECT count(*) FROM pg_constraint WHERE conrelid='public.order_items'::regclass AND contype='f') AS fk,
 (SELECT count(*) FROM pg_indexes WHERE schemaname='public' AND tablename='order_items') AS indexes,
 pg_get_serial_sequence('public.order_items','id') AS serial_sequence;
SELECT column_name,column_default,is_nullable FROM information_schema.columns
WHERE table_schema='public' AND table_name='order_items' ORDER BY ordinal_position;
SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint
WHERE conrelid='public.order_items'::regclass ORDER BY conname;
SELECT grantee,privilege_type FROM information_schema.table_privileges
WHERE table_schema='public' AND table_name='order_items' ORDER BY grantee,privilege_type;
SELECT * FROM public.order_items ORDER BY id;
BEGIN;
DO $$ BEGIN
 INSERT INTO public.order_items(order_id,product_id,quantity,unit_price) VALUES (1,1,1,1);
 RAISE EXCEPTION 'Неожиданно разрешён INSERT без id';
EXCEPTION WHEN not_null_violation THEN
 RAISE NOTICE 'Ожидаемая ошибка после -t: SQLSTATE %, %',SQLSTATE,SQLERRM;
END $$;
ROLLBACK;
-- END selective_check

-- BEGIN disaster
SELECT clock_timestamp() AS safe_point,current_database(),current_user,
 (SELECT count(*) FROM public.orders) AS orders_before,
 (SELECT count(*) FROM public.order_items) AS items_before;
BEGIN;
SET LOCAL lock_timeout='3s';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверная БД или роль'; END IF;
 IF (SELECT count(*) FROM public.orders)<>3 OR (SELECT count(*) FROM public.order_items)<>4 THEN
  RAISE EXCEPTION 'Неожиданное состояние перед симуляцией'; END IF;
END $$;
DELETE FROM public.order_items;
DELETE FROM public.orders;
COMMIT;
-- Время читается после COMMIT, а не второй now() в одной транзакции.
SELECT clock_timestamp() AS disaster_time,
 (SELECT count(*) FROM public.orders) AS orders_after,
 (SELECT count(*) FROM public.order_items) AS items_after;
-- END disaster

-- BEGIN database_acl
-- После createdb eshop: исходные владелец postgres, UTF8, C/C, лимит -1,
-- pg_default и стандартные PUBLIC TEMP/CONNECT заданы при создании базы.
-- Дополнительных database-level SET в исходной eshop не было.
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
END $$;
GRANT CONNECT ON DATABASE eshop TO eshop_readonly,eshop_app,eshop_report,eshop_manager;
ANALYZE;
-- END database_acl

-- BEGIN own_test_marker
COMMENT ON DATABASE eshop_restore_test IS 'LAB04 Epifanova 2026-12-03 restore test';
GRANT CONNECT ON DATABASE eshop_restore_test TO eshop_readonly,eshop_app,eshop_report,eshop_manager;
-- END own_test_marker

-- BEGIN own_test_check
SELECT shobj_description(oid,'pg_database') FROM pg_database WHERE datname='eshop_restore_test';
-- END own_test_check

-- BEGIN main_connections
SELECT pid,application_name,state FROM pg_stat_activity WHERE datname='eshop' ORDER BY pid;
-- END main_connections

-- BEGIN own_sessions
-- Только две собственные GUI-сессии, идентифицированные по PID и времени.
-- Параметры own_pid_1/2 задать в psql ПОСЛЕ просмотра; чужие PID не подставлять.
SELECT pid,application_name,backend_start,client_addr,state,xact_start
FROM pg_stat_activity WHERE pid IN (:own_pid_1,:own_pid_2);
-- END own_sessions

-- BEGIN close_own_sessions
SELECT pid,pg_terminate_backend(pid) AS closed FROM pg_stat_activity
WHERE datname='eshop' AND usename='postgres' AND pid IN (:own_pid_1,:own_pid_2)
AND client_addr='127.0.0.1'::inet AND state='idle' AND xact_start IS NULL
AND application_name IN ('DBeaver 26.2.0 - Main <eshop>','DBeaver 26.2.0 - Metadata <eshop>');
-- END close_own_sessions

-- Итоговые счётчики шести таблиц — запрос из 01_restore_checks.sql.

-- BEGIN wal_check
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
CHECKPOINT;
SELECT pg_switch_wal();
-- Повторить SELECT после короткого ожидания; статистику не сбрасывать.
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
-- END wal_check

-- Только для описанного в runbook ОТДЕЛЬНОГО PITR-экземпляра на порту 5433.
-- В ЛР4 эти команды не выполнялись; рабочая eshop ими не проверяется.
-- SELECT pg_is_in_recovery(),pg_is_wal_replay_paused(),pg_last_xact_replay_timestamp();
-- SELECT pg_wal_replay_resume(); -- лишь после отдельного решения завершить recovery.
