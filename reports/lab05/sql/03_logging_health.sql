-- ЛР5. postgres, eshop. Настройки менять только после внешней страховки конфигов.

-- BEGIN logging_before
SHOW config_file;
SHOW data_directory;
SHOW logging_collector;
SELECT pg_current_logfile();
SELECT name,setting,unit,context,source,sourcefile,pending_restart
FROM pg_settings WHERE name IN ('logging_collector','log_destination','log_directory','log_filename',
 'log_rotation_age','log_line_prefix','log_min_duration_statement','log_lock_waits','log_temp_files',
 'log_autovacuum_min_duration','log_statement','deadlock_timeout','lc_messages',
 'archive_mode','archive_command','wal_level','archive_timeout') ORDER BY name;
SELECT sourcefile,sourceline,name,setting,applied,error FROM pg_file_settings
WHERE name IN ('logging_collector','log_directory','log_filename','log_rotation_age','log_line_prefix',
 'log_min_duration_statement','log_lock_waits','log_temp_files','log_autovacuum_min_duration')
 OR error IS NOT NULL ORDER BY seqno;
-- END logging_before

-- BEGIN reload
SELECT pg_reload_conf();
-- END reload

-- BEGIN logging_screen
SELECT name,setting,unit,pending_restart FROM pg_settings
WHERE name IN ('logging_collector','log_directory','log_filename','log_rotation_age',
 'log_line_prefix','log_min_duration_statement','log_lock_waits','log_temp_files',
 'log_autovacuum_min_duration') ORDER BY name;
-- END logging_screen

-- BEGIN slow
SELECT pg_backend_pid(),current_setting('application_name'),clock_timestamp();
SELECT pg_sleep(0.7),count(*) FROM public.orders;
-- END slow

-- BEGIN connections_health
SELECT clock_timestamp() AS measured_at,version(),current_database(),current_user;
SELECT count(*) AS cluster_clients,current_setting('max_connections') AS max_connections,
 count(*) FILTER(WHERE state='active') AS active,
 count(*) FILTER(WHERE state='idle') AS idle,
 count(*) FILTER(WHERE state='idle in transaction') AS idle_in_tx,
 max(now()-xact_start) FILTER(WHERE state='idle in transaction') AS max_idle_tx,
 count(*) FILTER(WHERE datname='eshop') AS eshop_clients
FROM pg_stat_activity WHERE backend_type='client backend';
-- Мониторинговая сессия включена и объясняется в отчёте; фоны исключены.
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
-- END connections_health

-- BEGIN archive_verify
-- Контроль продолжения архивирования; существующие WAL не удаляются.
SELECT pg_switch_wal();
-- После короткого ожидания повторить connections_health и проверить архив.
-- END archive_verify
