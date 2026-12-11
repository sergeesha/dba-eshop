-- ЛР5. PostgreSQL 17, eshop, postgres. Выполнять ПО БЛОКАМ, не целиком.
-- Три независимых соединения: lab05_monitor, lab05_blocker, lab05_waiter.
-- После любого опыта оба изменяющих соединения завершаются ROLLBACK.

-- BEGIN clients
SELECT pid,usename,application_name,state,wait_event_type,wait_event,
 now()-xact_start AS tx_duration,now()-query_start AS query_duration,left(query,80) AS query_preview
FROM pg_stat_activity WHERE backend_type='client backend' AND pid<>pg_backend_pid()
ORDER BY tx_duration DESC NULLS LAST;
-- END clients

-- BEGIN processes
SELECT pid,backend_type,usename,application_name,state,wait_event_type,wait_event,
 now()-xact_start AS tx_duration,now()-query_start AS query_duration,left(query,80) AS query_preview
FROM pg_stat_activity WHERE pid<>pg_backend_pid() ORDER BY backend_type,pid;
-- END processes

-- BEGIN identify
SELECT pg_backend_pid() AS pid,current_database(),current_user,current_setting('application_name'),clock_timestamp();
-- END identify

-- BEGIN blocker
SET statement_timeout='2min';
SET idle_in_transaction_session_timeout='3min';
BEGIN;
SET LOCAL lock_timeout='5s';
UPDATE public.orders SET status='processing' WHERE id=1;
-- Без COMMIT: соединение остаётся idle in transaction.
-- END blocker

-- BEGIN idle_transactions
SELECT pid,usename,application_name,state,now()-xact_start AS tx_duration,left(query,80) AS last_query
FROM pg_stat_activity WHERE state='idle in transaction' ORDER BY xact_start;
-- END idle_transactions

-- BEGIN waiter
SET statement_timeout='2min';
SET idle_in_transaction_session_timeout='3min';
BEGIN;
SET LOCAL lock_timeout='90s';
UPDATE public.orders SET status='shipped' WHERE id=1;
-- END waiter

-- BEGIN blocking
SELECT blocked.pid AS blocked_pid,blocked.usename AS blocked_user,
 blocked.wait_event_type,blocked.wait_event,now()-blocked.query_start AS waiting,
 blocker.pid AS blocker_pid,blocker.usename AS blocker_user,blocker.state AS blocker_state,
 left(blocked.query,60) AS blocked_query,left(blocker.query,60) AS blocker_last_query
FROM pg_stat_activity blocked JOIN pg_stat_activity blocker
 ON blocker.pid=ANY(pg_blocking_pids(blocked.pid))
WHERE cardinality(pg_blocking_pids(blocked.pid))>0;
-- END blocking

-- BEGIN cancel_idle
-- :blocker_pid задаётся psql после сверки identify / pg_stat_activity.
-- Сигнал только своему idle-блокировщику. true не означает снятие блокировки.
SELECT pid,application_name,state,pg_cancel_backend(pid) AS cancel_sent
FROM pg_stat_activity WHERE pid=:blocker_pid AND pid<>pg_backend_pid()
 AND datname='eshop' AND usename='postgres' AND application_name='lab05_blocker'
 AND state='idle in transaction';
-- END cancel_idle

-- BEGIN rollback
ROLLBACK;
-- END rollback

-- BEGIN clean
SELECT pid,application_name,state,xact_start,wait_event_type,wait_event
FROM pg_stat_activity WHERE datname='eshop' AND application_name LIKE 'lab05_%' ORDER BY pid;
SELECT id,status,total_amount FROM public.orders ORDER BY id;
-- END clean
