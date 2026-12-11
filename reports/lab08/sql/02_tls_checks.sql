-- ЛР8. TLS: под postgres; клиентские проверки также через отдельные соединения.
-- BEGIN before_tls
SHOW ssl;
SELECT name,setting,context,pending_restart FROM pg_settings
WHERE name IN ('ssl','ssl_cert_file','ssl_key_file','ssl_min_protocol_version','listen_addresses','port');
SELECT session_user,current_user,current_database(),inet_server_addr(),inet_server_port(),
 s.pid,s.ssl,s.version,s.cipher,s.bits FROM pg_stat_ssl s WHERE pid=pg_backend_pid();
-- END before_tls

-- BEGIN enable_tls
-- Только после согласования изменения безопасности, создания сертификата и настройки ACL.
ALTER SYSTEM SET ssl = on;
ALTER SYSTEM SET ssl_cert_file = 'C:/DBA_private/lab8/tls/postgresql.crt';
ALTER SYSTEM SET ssl_key_file = 'C:/DBA_private/lab8/tls/postgresql.key';
SELECT pg_reload_conf();
-- END enable_tls

-- BEGIN hba_check
SELECT rule_number,line_number,type,database,user_name,address,netmask,auth_method,error
FROM pg_hba_file_rules ORDER BY rule_number;
SELECT sourcefile,sourceline,name,setting,applied,error FROM pg_file_settings
WHERE error IS NOT NULL OR name IN ('ssl','ssl_cert_file','ssl_key_file','shared_preload_libraries');
-- END hba_check

-- BEGIN tls_identity
-- Выполнять новым psql-соединением с заданным sslmode, включая тест verify-full.
SELECT session_user,current_user,current_database(),inet_server_port(),pg_backend_pid();
SELECT ssl,version,cipher,bits FROM pg_stat_ssl WHERE pid=pg_backend_pid();
SELECT count(*) AS visible_orders FROM orders;
SELECT status,count(*) FROM orders GROUP BY status ORDER BY status;
-- END tls_identity

-- BEGIN plaintext_probe
-- Ожидается отказ на этапе соединения: sslmode=disable под app_backend.
SELECT 1;
-- END plaintext_probe

-- BEGIN admin_tls
-- Только административная консоль PgBouncer через psql, порт 6432.
SHOW VERSION;
SHOW POOLS;
SHOW CLIENTS;
SHOW SERVERS;
-- END admin_tls

-- BEGIN endpoint_state
SELECT name,setting,context,source,pending_restart FROM pg_settings
WHERE name IN ('ssl','ssl_cert_file','ssl_key_file','ssl_min_protocol_version',
 'listen_addresses','port','log_min_duration_statement','logging_collector',
 'log_lock_waits','archive_mode','archive_command','wal_level','shared_preload_libraries') ORDER BY name;
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
SELECT pid,application_name,state,wait_event_type FROM pg_stat_activity
WHERE datname='eshop' AND pid<>pg_backend_pid()
 AND (state LIKE 'idle in transaction%' OR wait_event_type='Lock');
-- END endpoint_state
-- BEGIN reload_pool
-- Только собственный учебный пул, после сохранения исправленной конфигурации.
RELOAD;
RECONNECT eshop;
-- END reload_pool

-- BEGIN screen_tls
SELECT current_database() AS database,current_user AS role,inet_server_port() AS server_port,
 ssl,version,cipher,bits FROM pg_stat_ssl WHERE pid=pg_backend_pid();
-- END screen_tls
-- BEGIN screen_pool
-- Через eshop_PgBouncer; pg_stat_ssl описывает серверный участок PgBouncer -> PostgreSQL.
SELECT current_database() AS database,current_user AS role,
 (SELECT ssl FROM pg_stat_ssl WHERE pid=pg_backend_pid()) AS server_tls,
 (SELECT version FROM pg_stat_ssl WHERE pid=pg_backend_pid()) AS tls_version,
 count(*) AS visible_orders,count(*) FILTER(WHERE status='pending') AS pending,
 count(*) FILTER(WHERE status='processing') AS processing FROM orders;
-- END screen_pool
-- BEGIN review_authentication
SELECT name,setting,context FROM pg_settings WHERE name IN
 ('hba_file','data_directory','log_directory','log_filename','log_truncate_on_rotation','log_rotation_age');
SELECT rule_number,line_number,type,database,user_name,address,netmask,auth_method,error
FROM pg_hba_file_rules ORDER BY rule_number;
SELECT rolname,rolsuper,rolcanlogin,rolbypassrls,
 CASE WHEN rolpassword IS NULL OR rolpassword='' THEN 'empty'
 WHEN rolpassword LIKE 'SCRAM-SHA-256$%' THEN 'SCRAM-SHA-256' ELSE 'other' END AS password_format
FROM pg_authid WHERE rolcanlogin ORDER BY rolname;
-- END review_authentication
-- BEGIN authentication_probe
SELECT current_database(),session_user,current_user,
 (SELECT ssl FROM pg_stat_ssl WHERE pid=pg_backend_pid()) AS tls;
-- END authentication_probe

-- BEGIN replication_probe
-- Только соединение repl_user с replication=true; команда протокола, без изменения WAL/слотов.
IDENTIFY_SYSTEM;
-- END replication_probe