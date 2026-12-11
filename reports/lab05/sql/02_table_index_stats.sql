-- ЛР5. Запускать по отмеченным блокам. VACUUM — вне транзакции.
-- BEGIN inventory
-- ЛР5. Исходный и итоговый контроль eshop под postgres.
-- Только чтение и проверка доступа ролей с откатом транзакции.
SELECT current_database(),current_user,version(),inet_server_addr(),inet_server_port(),clock_timestamp();
-- Существующая проверочная БД предыдущей работы: только просмотр наличия.
SELECT datname FROM pg_database WHERE datname='eshop_restore_test';
SELECT datname,pg_get_userbyid(datdba) AS owner,pg_encoding_to_char(encoding) AS encoding,
datcollate,datctype,datlocprovider,datlocale,datconnlimit,datacl,
pg_tablespace_location(dattablespace) AS tablespace_path
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_db_role_setting WHERE setdatabase IN
(0,(SELECT oid FROM pg_database WHERE datname=current_database()));
SELECT pid,application_name,client_addr,state FROM pg_stat_activity
WHERE datname IN ('eshop','eshop_restore_test') ORDER BY pid;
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
SELECT current_user,id,status FROM public.orders ORDER BY id;
RESET ROLE;
SET LOCAL ROLE eshop_manager;
SELECT current_user,count(*) AS manager_orders FROM public.orders;
RESET ROLE;
ROLLBACK;
SELECT name,setting,pending_restart FROM pg_settings
WHERE name IN ('wal_level','archive_mode','archive_command','archive_timeout');
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
-- END inventory

-- BEGIN table_stats
SELECT relname,seq_scan,idx_scan,n_live_tup,n_dead_tup,
 round(n_dead_tup::numeric/NULLIF(n_live_tup+n_dead_tup,0)*100,1) AS dead_pct,
 last_vacuum,last_autovacuum,last_autoanalyze
FROM pg_stat_user_tables ORDER BY relname;
-- END table_stats

-- BEGIN products_measure
SELECT clock_timestamp() AS measured_at,relname,n_live_tup,n_dead_tup,
 round(n_dead_tup::numeric/NULLIF(n_live_tup+n_dead_tup,0)*100,1) AS dead_pct,
 pg_relation_size(relid) AS heap_bytes,pg_size_pretty(pg_relation_size(relid)) AS heap_size,
 last_vacuum,last_autovacuum,last_analyze,
 (SELECT reloptions FROM pg_class WHERE oid=relid) AS reloptions
FROM pg_stat_user_tables WHERE relid='public.products'::regclass;
SELECT id,stock_qty FROM public.products ORDER BY id;
-- END products_measure

-- BEGIN disable_autovacuum
SET lock_timeout='5s';
ALTER TABLE public.products SET (autovacuum_enabled=false);
-- END disable_autovacuum

-- BEGIN make_dead
-- Три строки x 2 UPDATE x 10 итераций = 60 обновлений. Итоговый stock_qty прежний.
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' OR (SELECT count(*) FROM public.products)<>3
 THEN RAISE EXCEPTION 'Неожиданная БД, роль или набор товаров'; END IF;
 FOR i IN 1..10 LOOP
  UPDATE public.products SET stock_qty=stock_qty+1;
  UPDATE public.products SET stock_qty=stock_qty-1;
 END LOOP;
END $$;
-- END make_dead

-- BEGIN vacuum_analyze
SET lock_timeout='5s';
SET statement_timeout='2min';
VACUUM ANALYZE public.products;
-- END vacuum_analyze

-- BEGIN vacuum_full
-- Только после просмотра clients: нет чужих активных операций с products.
SET lock_timeout='5s';
SET statement_timeout='2min';
VACUUM FULL public.products;
-- END vacuum_full

-- BEGIN restore_autovacuum
-- Исходные reloptions проверяются ДО опыта. RESET подходит при исходном default.
SET lock_timeout='5s';
ALTER TABLE public.products RESET (autovacuum_enabled);
-- END restore_autovacuum

-- BEGIN index_stats
SELECT relname AS table_name,indexrelname AS index_name,idx_scan,
 pg_relation_size(indexrelid) AS index_bytes,pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM pg_stat_user_indexes ORDER BY idx_scan,pg_relation_size(indexrelid) DESC,indexrelname;
SELECT count(*) AS zero_scan_indexes,string_agg(indexrelname,', ' ORDER BY indexrelname) AS names
FROM pg_stat_user_indexes WHERE idx_scan=0;
-- END index_stats

-- BEGIN cache
SELECT datname,blks_hit,blks_read,stats_reset,
 round(blks_hit::numeric/NULLIF(blks_hit+blks_read,0)*100,2) AS database_hit_pct
FROM pg_stat_database WHERE datname='eshop';
SELECT sum(heap_blks_read) AS heap_read,sum(heap_blks_hit) AS heap_hit,
 round(sum(heap_blks_hit)::numeric/NULLIF(sum(heap_blks_hit)+sum(heap_blks_read),0),6) AS heap_ratio,
 round(sum(heap_blks_hit)::numeric/NULLIF(sum(heap_blks_hit)+sum(heap_blks_read),0)*100,2) AS heap_hit_pct
FROM pg_statio_user_tables;
-- END cache

-- BEGIN top_dead
SELECT relname,n_live_tup,n_dead_tup,
 round(n_dead_tup::numeric/NULLIF(n_live_tup+n_dead_tup,0)*100,1) AS dead_pct
FROM pg_stat_user_tables ORDER BY dead_pct DESC NULLS LAST,relname LIMIT 5;
-- END top_dead

