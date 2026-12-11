-- ЛР3. Проверка конфигурации и реального архивирования, под postgres.
SELECT pg_reload_conf();
SELECT name,setting,pending_restart FROM pg_settings
WHERE name IN ('wal_level','archive_mode','archive_timeout','archive_command','max_wal_senders');
SELECT rule_number,type,database,user_name,address,auth_method,error FROM pg_hba_file_rules ORDER BY rule_number;
SELECT archived_count,failed_count,last_archived_wal,last_archived_time,
last_failed_wal,last_failed_time,stats_reset FROM pg_stat_archiver;
-- Даже при отсутствии пользовательских изменений создаёт запись WAL,
-- чтобы pg_switch_wal не оказался пустой операцией. Данные eshop не меняются.
CHECKPOINT;
SELECT pg_switch_wal() AS switched_at;
-- Повторить следующий SELECT после короткого ожидания; статистику не сбрасывать.
SELECT archived_count,failed_count,last_archived_wal,last_archived_time,
last_failed_wal,last_failed_time,stats_reset FROM pg_stat_archiver;
