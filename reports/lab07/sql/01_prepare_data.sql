-- ЛР7. Под postgres в eshop. Запускать по именованным блокам.
-- BEGIN inventory
SELECT current_database(),current_user,version(),inet_server_addr(),inet_server_port(),clock_timestamp();
SELECT datname FROM pg_database WHERE datname='eshop_lab7_safety_check';
SELECT datname,pg_get_userbyid(datdba) AS owner,pg_encoding_to_char(encoding) AS encoding,
datcollate,datctype,datlocprovider,datlocale,datconnlimit,datacl,
pg_tablespace_location(dattablespace) AS tablespace_path
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_db_role_setting WHERE setdatabase IN
(0,(SELECT oid FROM pg_database WHERE datname=current_database()));
SELECT pid,application_name,client_addr,state FROM pg_stat_activity
WHERE datname IN ('eshop','eshop_lab7_safety_check') ORDER BY pid;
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

-- END inventory

-- BEGIN environment
SELECT name,setting,unit,source,sourcefile,pending_restart FROM pg_settings
WHERE name IN ('shared_preload_libraries','shared_buffers','work_mem','max_parallel_workers_per_gather',
 'log_min_duration_statement','logging_collector','log_line_prefix','lc_messages','log_lock_waits',
 'log_directory','log_filename','log_rotation_age','log_temp_files','log_autovacuum_min_duration',
 'archive_mode','archive_command','archive_timeout','wal_level','data_directory','config_file') ORDER BY name;
SELECT pid,datname,usename,application_name,state,xact_start,wait_event_type FROM pg_stat_activity
WHERE backend_type='client backend' AND pid<>pg_backend_pid() ORDER BY pid;
SELECT name,default_version,installed_version FROM pg_available_extensions WHERE name='pg_stat_statements';
SELECT pg_postmaster_start_time(),pg_current_logfile();

-- END environment

-- BEGIN redistribute
-- Разовый массовый UPDATE: только после проверки страховочного восстановления.
SELECT setseed(0.42);   -- одинаковые данные у всех студентов

UPDATE orders o
SET    status = CASE
                    WHEN g.r < 0.02 THEN 'pending'      --  2 %
                    WHEN g.r < 0.05 THEN 'processing'   --  3 %
                    WHEN g.r < 0.10 THEN 'shipped'      --  5 %
                    WHEN g.r < 0.95 THEN 'delivered'    -- 85 %
                    ELSE                 'cancelled'    --  5 %
                END
FROM   (SELECT id, random() AS r FROM orders) AS g
WHERE  g.id = o.id;

VACUUM ANALYZE orders;   -- UPDATE оставил 200 000 мёртвых версий строк; ANALYZE обновляет статистику

SELECT status, count(*) FROM orders GROUP BY status ORDER BY 2 DESC;
-- END redistribute

-- BEGIN safety_marker
COMMENT ON DATABASE eshop_lab7_safety_check IS 'LAB07 Epifanova safety verification';
-- END safety_marker
-- BEGIN safety_owner
SELECT shobj_description(oid,'pg_database') FROM pg_database WHERE datname='eshop_lab7_safety_check';
-- END safety_owner
-- BEGIN invariants
-- Данные после перераспределения: эксперимент autovacuum меняет только created_at заказов.
SELECT 'customers' AS table_name,md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id)::text,'[]')) AS fingerprint FROM customers t
UNION ALL SELECT 'products',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id)::text,'[]')) FROM products t
UNION ALL SELECT 'orders_except_created_at',md5(coalesce(jsonb_agg(to_jsonb(t)-'created_at' ORDER BY id)::text,'[]')) FROM orders t
UNION ALL SELECT 'order_items',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id)::text,'[]')) FROM order_items t
UNION ALL SELECT 'audit_log',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id)::text,'[]')) FROM audit_log t
UNION ALL SELECT 'price_history',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id)::text,'[]')) FROM price_history t;
-- END invariants
-- BEGIN screen_final
WITH counts AS (
 SELECT 'customers' AS table_name,count(*) AS rows FROM customers
 UNION ALL SELECT 'products',count(*) FROM products
 UNION ALL SELECT 'orders',count(*) FROM orders
 UNION ALL SELECT 'order_items',count(*) FROM order_items
 UNION ALL SELECT 'audit_log',count(*) FROM audit_log
 UNION ALL SELECT 'price_history',count(*) FROM price_history
) SELECT current_user,table_name,rows FROM counts ORDER BY table_name;
-- END screen_final
-- BEGIN final_checks
SELECT current_database(),current_user,version(),clock_timestamp();
SELECT count(*) AS orphan_orders FROM orders o LEFT JOIN customers c ON c.id=o.customer_id WHERE c.id IS NULL;
SELECT count(*) AS orphan_items FROM order_items i LEFT JOIN orders o ON o.id=i.order_id LEFT JOIN products p ON p.id=i.product_id WHERE o.id IS NULL OR p.id IS NULL;
SELECT count(*) AS constraints,count(*) FILTER(WHERE NOT convalidated) AS unvalidated FROM pg_constraint WHERE connamespace='public'::regnamespace;
SELECT count(*) AS indexes,count(*) FILTER(WHERE NOT i.indisvalid OR NOT i.indisready) AS invalid
FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace;
SELECT relname,relrowsecurity,relforcerowsecurity,reloptions FROM pg_class WHERE oid IN ('orders'::regclass,'customers'::regclass);
SELECT count(*) AS policies FROM pg_policies WHERE schemaname='public';
SELECT name,setting,pending_restart FROM pg_settings WHERE name IN ('shared_preload_libraries','log_min_duration_statement','logging_collector','log_lock_waits','log_line_prefix','lc_messages','wal_level','archive_mode','archive_command','archive_timeout','work_mem','enable_seqscan');
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
SELECT pid,application_name,state,xact_start,wait_event_type,wait_event FROM pg_stat_activity
WHERE datname='eshop' AND pid<>pg_backend_pid() AND (state LIKE 'idle in transaction%' OR wait_event_type='Lock');
SELECT rolname,has_table_privilege(rolname,'public.orders','SELECT') AS select_orders FROM pg_roles WHERE rolname='app_backend';
-- END final_checks
