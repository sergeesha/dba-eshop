-- ЛР7. Autovacuum: выполнять по этапам, UPDATE фиксируются, параметры остаются для orders.
-- BEGIN settings
SELECT name,setting,unit FROM pg_settings WHERE name LIKE 'autovacuum%' OR name IN
('track_counts','vacuum_cost_delay','vacuum_cost_limit','max_connections','work_mem','enable_seqscan') ORDER BY name;
SELECT relname,reltuples,reloptions FROM pg_class WHERE oid='orders'::regclass;
-- END settings
-- BEGIN stats
SELECT clock_timestamp() AS measured_at,s.n_live_tup,s.n_dead_tup,c.reltuples,
 round(50+0.2*c.reltuples) AS threshold_default,round(50+0.01*c.reltuples) AS threshold_tuned,
 s.autovacuum_count,s.last_autovacuum,s.last_autoanalyze,s.vacuum_count,s.last_vacuum
FROM pg_stat_user_tables s JOIN pg_class c ON c.oid=s.relid WHERE s.relname='orders';
-- END stats
-- BEGIN update_1000
UPDATE orders SET created_at=created_at+INTERVAL '1 second' WHERE id%200=0;
-- END update_1000
-- BEGIN tune
ALTER TABLE orders SET(autovacuum_vacuum_scale_factor=0.01,autovacuum_analyze_scale_factor=0.005);
SELECT relname,reloptions FROM pg_class WHERE oid='orders'::regclass;
-- END tune
-- BEGIN update_4000
UPDATE orders SET created_at=created_at+INTERVAL '1 second' WHERE id%50=0;
-- END update_4000
-- BEGIN progress
SELECT clock_timestamp(),pid,relid::regclass AS table_name,phase FROM pg_stat_progress_vacuum;
SELECT pid,backend_type,query_start,wait_event_type,wait_event,left(query,100) AS query
FROM pg_stat_activity WHERE backend_type='autovacuum worker';
-- END progress
-- BEGIN vacuum_manual
-- Вне транзакции, только после подтверждения автоматического запуска.
VACUUM (ANALYZE, VERBOSE) orders;
-- END vacuum_manual
-- BEGIN screen_stats
SELECT n_live_tup AS live,n_dead_tup AS dead,autovacuum_count AS auto_runs
FROM pg_stat_user_tables WHERE relname='orders';
-- END screen_stats
