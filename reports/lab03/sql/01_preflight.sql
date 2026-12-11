-- ЛР3. Под postgres в eshop, до и после резервирования; только чтение.
SELECT current_database(),current_user,session_user,version(),inet_server_addr(),inet_server_port();
SELECT datname,pg_get_userbyid(datdba) AS owner,pg_database_size(oid) AS bytes
FROM pg_database ORDER BY datname;
SELECT name,setting,context,pending_restart FROM pg_settings
WHERE name IN ('data_directory','config_file','hba_file','wal_level','max_wal_senders',
'archive_mode','archive_command','archive_timeout','ssl','logging_collector',
'log_statement','log_min_error_statement','password_encryption') ORDER BY name;
SELECT spcname,pg_tablespace_location(oid) FROM pg_tablespace;
SELECT rule_number,type,database,user_name,address,auth_method,error
FROM pg_hba_file_rules ORDER BY rule_number;
SELECT * FROM pg_stat_archiver;

SELECT 'customers' AS table_name,count(*) AS rows FROM public.customers
UNION ALL SELECT 'products',count(*) FROM public.products
UNION ALL SELECT 'orders',count(*) FROM public.orders
UNION ALL SELECT 'order_items',count(*) FROM public.order_items
UNION ALL SELECT 'audit_log',count(*) FROM public.audit_log
UNION ALL SELECT 'price_history',count(*) FROM public.price_history ORDER BY table_name;
SELECT * FROM public.customers ORDER BY id;
SELECT * FROM public.products ORDER BY id;
SELECT * FROM public.orders ORDER BY id;
SELECT * FROM public.order_items ORDER BY id;
SELECT o.id,o.total_amount,sum(i.quantity*i.unit_price) AS calculated
FROM public.orders o JOIN public.order_items i ON i.order_id=o.id GROUP BY o.id ORDER BY o.id;
SELECT conrelid::regclass,conname,pg_get_constraintdef(oid)
FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conname;
SELECT c.relname,a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,
pg_get_expr(d.adbin,d.adrelid) AS default_value
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname,a.attnum;
SELECT c.relname,pg_get_userbyid(c.relowner) AS owner,c.relacl,c.relrowsecurity,c.relforcerowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','S') ORDER BY c.relname;
SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname;
SELECT defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl FROM pg_default_acl;
SELECT rolname,rolcanlogin,rolreplication,rolsuper,rolcreatedb,rolcreaterole,rolbypassrls
FROM pg_roles WHERE rolname IN ('postgres','analyst_ivanova','app_backend','eshop_readonly',
'eshop_app','eshop_report','analyst_petrov','eshop_manager','manager_smirnov','repl_user') ORDER BY rolname;
SELECT member::regrole,roleid::regrole,admin_option,inherit_option,set_option
FROM pg_auth_members ORDER BY member::regrole::text,roleid::regrole::text;
-- Только тип верификатора, без секретного значения.
SELECT rolname,rolpassword IS NOT NULL AS has_verifier,
CASE WHEN rolpassword LIKE 'SCRAM-SHA-256$%' THEN 'SCRAM-SHA-256'
WHEN rolpassword LIKE 'md5%' THEN 'MD5' ELSE 'none/other' END AS verifier_type
FROM pg_authid WHERE rolname IN ('repl_user','analyst_ivanova','app_backend');
SELECT pid,usename,state FROM pg_stat_activity
WHERE datname='eshop' AND state LIKE 'idle in transaction%';

-- Отпечатки исходных данных: одинаковый запрос до/после, даты не исключаются.
SELECT t.table_name,md5(t.payload) AS data_fingerprint FROM (
 SELECT 'customers' AS table_name,coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') AS payload FROM public.customers c
 UNION ALL SELECT 'products',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.products c
 UNION ALL SELECT 'orders',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.orders c
 UNION ALL SELECT 'order_items',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.order_items c
 UNION ALL SELECT 'audit_log',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.audit_log c
 UNION ALL SELECT 'price_history',coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.id)::text,'[]') FROM public.price_history c
) t ORDER BY t.table_name;
