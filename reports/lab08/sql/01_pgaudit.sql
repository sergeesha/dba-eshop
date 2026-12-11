-- ЛР8. Аудит и исходная проверка. Запускать по именованным блокам.
-- BEGIN baseline
SELECT current_database(),current_user,version(),inet_server_addr(),inet_server_port(),clock_timestamp();
SELECT datname,pg_get_userbyid(datdba) AS owner,pg_encoding_to_char(encoding) AS encoding,
datcollate,datctype,datlocprovider,datlocale,datconnlimit,datacl,
pg_tablespace_location(dattablespace) AS tablespace_path
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_db_role_setting WHERE setdatabase IN
(0,(SELECT oid FROM pg_database WHERE datname=current_database()));
SELECT pid,application_name,client_addr,state FROM pg_stat_activity
WHERE datname='eshop' ORDER BY pid;
SELECT 'customers' AS table_name,count(*) AS rows FROM public.customers
UNION ALL SELECT 'products',count(*) FROM public.products
UNION ALL SELECT 'orders',count(*) FROM public.orders
UNION ALL SELECT 'order_items',count(*) FROM public.order_items
UNION ALL SELECT 'audit_log',count(*) FROM public.audit_log
UNION ALL SELECT 'price_history',count(*) FROM public.price_history ORDER BY table_name;
-- Образец строк; точное сравнение всего набора ниже по отпечаткам.
SELECT * FROM public.customers ORDER BY id LIMIT 5;
SELECT * FROM public.products ORDER BY id LIMIT 5;
SELECT * FROM public.orders ORDER BY id LIMIT 5;
SELECT * FROM public.order_items ORDER BY id LIMIT 5;
SELECT o.id,o.total_amount,sum(i.quantity*i.unit_price) AS calculated
FROM public.orders o JOIN public.order_items i ON i.order_id=o.id GROUP BY o.id ORDER BY o.id LIMIT 5;
SELECT c.relname,a.attname,format_type(a.atttypid,a.atttypmod) AS type,a.attnotnull,
pg_get_expr(d.adbin,d.adrelid) AS default_value
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname,a.attnum;
SELECT conrelid::regclass,conname,convalidated,pg_get_constraintdef(oid)
FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conname;
SELECT i.tablename,i.indexname,i.indexdef,x.indisvalid,x.indisready
FROM pg_indexes i JOIN pg_index x ON x.indexrelid=to_regclass(format('%I.%I',i.schemaname,i.indexname))
WHERE i.schemaname='public' ORDER BY i.indexname;
SELECT c.relname,pg_get_userbyid(c.relowner) AS owner,c.relacl,c.relrowsecurity,c.relforcerowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','S') ORDER BY c.relname;
SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname;
SELECT defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl
FROM pg_default_acl ORDER BY defaclrole::regrole::text,defaclnamespace::regnamespace::text,defaclobjtype;
SELECT rolname,rolcanlogin,rolreplication,rolsuper,rolcreatedb,rolcreaterole,rolbypassrls
FROM pg_roles WHERE rolname IN ('postgres','analyst_ivanova','app_backend','eshop_readonly',
'eshop_app','eshop_report','analyst_petrov','eshop_manager','manager_smirnov','repl_user') ORDER BY rolname;
SELECT member::regrole,roleid::regrole,admin_option,inherit_option,set_option
FROM pg_auth_members ORDER BY member::regrole::text,roleid::regrole::text;
SELECT 'customers_id_seq' AS sequence_name,last_value,is_called FROM public.customers_id_seq
UNION ALL SELECT 'products_id_seq',last_value,is_called FROM public.products_id_seq
UNION ALL SELECT 'orders_id_seq',last_value,is_called FROM public.orders_id_seq
UNION ALL SELECT 'order_items_id_seq',last_value,is_called FROM public.order_items_id_seq
UNION ALL SELECT 'audit_log_id_seq',last_value,is_called FROM public.audit_log_id_seq
UNION ALL SELECT 'price_history_id_seq',last_value,is_called FROM public.price_history_id_seq
ORDER BY sequence_name;
SELECT sequencename,start_value,min_value,max_value,increment_by,cycle,cache_size
FROM pg_sequences WHERE schemaname='public' ORDER BY sequencename;
SELECT t.table_name,md5(t.payload) AS data_fingerprint FROM (
 SELECT 'customers' AS table_name,coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') AS payload FROM public.customers c
 UNION ALL SELECT 'products',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.products c
 UNION ALL SELECT 'orders',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.orders c
 UNION ALL SELECT 'order_items',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.order_items c
 UNION ALL SELECT 'audit_log',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.audit_log c
 UNION ALL SELECT 'price_history',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.price_history c
) t ORDER BY t.table_name;
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region='MSK';
SELECT current_user,count(*) AS msk_customers FROM public.customers;
RESET ROLE;
SET LOCAL ROLE app_backend;
SELECT current_user,status,count(*) FROM public.orders GROUP BY status ORDER BY status;
RESET ROLE;
SET LOCAL ROLE eshop_manager;
SELECT current_user,count(*) AS manager_orders FROM public.orders;
RESET ROLE;
ROLLBACK;
SELECT name,setting,pending_restart FROM pg_settings
WHERE name IN ('wal_level','archive_mode','archive_command','archive_timeout');
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
SELECT name,setting,unit,context,source,sourcefile,pending_restart
FROM pg_settings WHERE name IN ('data_directory','config_file','hba_file','ident_file',
 'shared_preload_libraries','log_min_duration_statement','logging_collector','log_line_prefix',
 'log_lock_waits','log_statement','log_duration','log_parameter_max_length',
 'log_parameter_max_length_on_error','log_min_duration_sample','log_transaction_sample_rate',
 'log_directory','log_filename','log_rotation_age','log_rotation_size','log_truncate_on_rotation',
 'wal_level','archive_mode','archive_command','archive_timeout','ssl','ssl_cert_file','ssl_key_file',
 'ssl_min_protocol_version','listen_addresses','port','password_encryption') ORDER BY name;
SELECT extname,extversion FROM pg_extension ORDER BY extname;
SELECT name,default_version,installed_version FROM pg_available_extensions WHERE name IN ('pgaudit','pgcrypto');
SELECT line_number,type,database,user_name,address,netmask,auth_method,error FROM pg_hba_file_rules ORDER BY rule_number;
SELECT rolname,rolcanlogin,rolsuper,rolbypassrls,
 CASE WHEN rolpassword IS NULL OR rolpassword='' THEN 'empty'
      WHEN rolpassword LIKE 'SCRAM-SHA-256$%' THEN 'SCRAM-SHA-256'
      ELSE 'other' END AS password_format
FROM pg_authid WHERE rolcanlogin ORDER BY rolname;
SELECT count(*) AS customers,count(phone) AS filled_phone,
 count(*) FILTER(WHERE phone IS NULL) AS null_phone FROM customers;
SELECT to_regclass('public.audit_test_table') AS test_table,
 count(*) FILTER(WHERE email='audit@test.com') AS test_customer_conflicts FROM customers;
SELECT pg_current_logfile(),pg_postmaster_start_time();
SELECT 'eshop_lab8_safety_check' AS database_name,
 EXISTS(SELECT 1 FROM pg_database WHERE datname='eshop_lab8_safety_check') AS already_exists;
-- END baseline

-- BEGIN preload
-- Только после установки совместимой DLL, страховочной копии и согласования перезапуска.
-- Каждый элемент передаётся ALTER SYSTEM отдельно; существующие библиотеки сохраняются.
WITH existing AS (
 SELECT trim(both '"' from btrim(lib)) AS lib,ord
 FROM regexp_split_to_table(current_setting('shared_preload_libraries'),'\s*,\s*')
 WITH ORDINALITY AS t(lib,ord) WHERE btrim(lib)<>''
), libs AS (
 SELECT lib,min(ord) AS ord FROM existing GROUP BY lib
 UNION ALL SELECT 'pgaudit',2147483647 WHERE NOT EXISTS(SELECT 1 FROM existing WHERE lib='pgaudit')
)
SELECT format('ALTER SYSTEM SET shared_preload_libraries = %s;',
 string_agg(quote_literal(lib),', ' ORDER BY ord)) FROM libs
\gexec
SELECT name,setting,applied,error FROM pg_file_settings
WHERE name='shared_preload_libraries' OR error IS NOT NULL;
-- END preload

-- BEGIN configure_audit
-- После успешного согласованного перезапуска PostgreSQL.
CREATE EXTENSION IF NOT EXISTS pgaudit;
ALTER SYSTEM SET pgaudit.log = 'write,ddl,role';
ALTER SYSTEM SET pgaudit.log_catalog = off;
ALTER SYSTEM SET pgaudit.log_relation = on;
ALTER SYSTEM SET pgaudit.log_statement_once = off;
ALTER SYSTEM SET pgaudit.log_parameter = off;
DO $audit_role$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='eshop_auditor') THEN
  CREATE ROLE eshop_auditor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
 ELSIF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='eshop_auditor'
   AND (rolcanlogin OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)) THEN
  RAISE EXCEPTION 'Существующая роль eshop_auditor требует проверки; её права не изменены';
 END IF;
END $audit_role$;
GRANT SELECT ON public.customers,public.orders TO eshop_auditor;
ALTER SYSTEM SET pgaudit.role = 'eshop_auditor';
SELECT pg_reload_conf();
-- END configure_audit

-- BEGIN audit_state
-- Проверять новым соединением после reload.
SELECT extname,extversion FROM pg_extension WHERE extname IN ('pgaudit','pg_stat_statements','pgcrypto');
SELECT name,setting,source,pending_restart FROM pg_settings
WHERE name LIKE 'pgaudit.%' OR name='shared_preload_libraries' ORDER BY name;
SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls
FROM pg_roles WHERE rolname='eshop_auditor';
SELECT pg_current_logfile(),pg_backend_pid(),session_user,current_user;
-- END audit_state

-- BEGIN audit_conflicts
SELECT count(*) AS email_conflicts FROM customers WHERE email='audit@test.com';
SELECT to_regclass('public.audit_test_table') AS existing_test_table;
-- END audit_conflicts
-- BEGIN audit_insert
BEGIN;
SET LOCAL log_parameter_max_length=0;
SET LOCAL log_parameter_max_length_on_error=0;
INSERT INTO customers(name,email,region) VALUES('Аудит-тест','audit@test.com','MSK');
-- END audit_insert
-- BEGIN audit_update
-- Параметр передаётся отдельно через PQexecParams; в журнале нет значения телефона.
UPDATE customers SET phone=$1::text WHERE email='audit@test.com';
-- END audit_update
-- BEGIN audit_cleanup
DELETE FROM customers WHERE email='audit@test.com';
CREATE TABLE audit_test_table(id SERIAL PRIMARY KEY,val TEXT);
DROP TABLE audit_test_table;
COMMIT;
-- END audit_cleanup

-- BEGIN safety_names
SELECT datname,pg_get_userbyid(datdba) AS owner FROM pg_database WHERE datname='eshop_lab8_safety_check';
-- END safety_names

-- BEGIN screen_audit
-- Под postgres: фактические команды из журнала, без полных SQL-листингов.
-- escape сохраняет ASCII-поля AUDIT и исключает ошибки декодирования служебных строк Windows.
WITH lines AS (
 SELECT line FROM regexp_split_to_table(encode(pg_read_binary_file(pg_current_logfile()),'escape'),E'\n') AS line
 WHERE line LIKE '%AUDIT: SESSION,%'
), events AS (
 SELECT split_part(split_part(line,'AUDIT: ',2),',',4) AS class,
 split_part(split_part(line,'AUDIT: ',2),',',5) AS command,
 split_part(split_part(line,'AUDIT: ',2),',',7) AS object FROM lines
)
SELECT current_database() AS database,
 (SELECT extversion FROM pg_extension WHERE extname='pgaudit') AS pgaudit,
 class,command,object FROM events
WHERE (object='public.customers' AND command IN ('INSERT','UPDATE','DELETE'))
 OR (object='public.audit_test_table' AND command IN ('CREATE TABLE','DROP TABLE'))
GROUP BY class,command,object ORDER BY class,command;
-- END screen_audit

-- BEGIN screen_analyst_audit
SELECT split_part(split_part(line,'user=',2),',',1) AS user_name,
 split_part(split_part(line,'AUDIT: ',2),',',1) AS audit_type,
 split_part(split_part(line,'AUDIT: ',2),',',4) AS class,
 split_part(split_part(line,'AUDIT: ',2),',',5) AS command,
 split_part(split_part(line,'AUDIT: ',2),',',7) AS object
FROM regexp_split_to_table(encode(pg_read_binary_file(pg_current_logfile()),'escape'),E'\n') AS line
WHERE line LIKE '%user=analyst_ivanova,%AUDIT: OBJECT,%READ,SELECT,TABLE,public.customers,%'
ORDER BY line DESC LIMIT 3;
-- END screen_analyst_audit
