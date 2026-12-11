-- ЛР6. Под postgres в eshop, запускать по блокам. Наполнение разрушительно.
-- BEGIN inventory
SELECT current_database(),current_user,version(),inet_server_addr(),inet_server_port(),clock_timestamp();
SELECT datname FROM pg_database WHERE datname='eshop_lab6_safety_check';
SELECT datname,pg_get_userbyid(datdba) AS owner,pg_encoding_to_char(encoding) AS encoding,
datcollate,datctype,datlocprovider,datlocale,datconnlimit,datacl,
pg_tablespace_location(dattablespace) AS tablespace_path
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_db_role_setting WHERE setdatabase IN
(0,(SELECT oid FROM pg_database WHERE datname=current_database()));
SELECT pid,application_name,client_addr,state FROM pg_stat_activity
WHERE datname IN ('eshop','eshop_lab6_safety_check') ORDER BY pid;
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

-- BEGIN safety_marker
COMMENT ON DATABASE eshop_lab6_safety_check IS 'LAB06 Epifanova safety verification';
-- END safety_marker

-- BEGIN safety_owner
SELECT shobj_description(oid,'pg_database') FROM pg_database WHERE datname='eshop_lab6_safety_check';
-- END safety_owner

-- BEGIN distributions
SELECT 'customers' AS table_name,count(*) AS rows FROM public.customers
UNION ALL SELECT 'products',count(*) FROM public.products
UNION ALL SELECT 'orders',count(*) FROM public.orders
UNION ALL SELECT 'order_items',count(*) FROM public.order_items
UNION ALL SELECT 'audit_log',count(*) FROM public.audit_log
UNION ALL SELECT 'price_history',count(*) FROM public.price_history ORDER BY table_name;
SELECT region,count(*),round(100.0*count(*)/sum(count(*)) OVER(),2) AS pct FROM public.customers GROUP BY region ORDER BY region;
SELECT status,count(*),round(100.0*count(*)/sum(count(*)) OVER(),2) AS pct FROM public.orders GROUP BY status ORDER BY status;
SELECT min(created_at),max(created_at),count(*) FILTER(WHERE created_at>now()-interval '30 days') AS last_30_days,
 count(*) FILTER(WHERE created_at<now()-interval '700 days') AS older_700_days FROM public.orders;
SELECT min(n) AS min_items,max(n) AS max_items,count(*) AS orders_count FROM
 (SELECT o.id,count(i.id) n FROM public.orders o LEFT JOIN public.order_items i ON i.order_id=o.id GROUP BY o.id) s;
SELECT relname,pg_relation_size(oid) AS bytes,pg_relation_size(oid)/current_setting('block_size')::int AS pages,
 pg_size_pretty(pg_relation_size(oid)) AS size FROM pg_class WHERE relnamespace='public'::regnamespace
 AND relkind='r' ORDER BY relname;
-- END distributions

-- BEGIN seed
-- ТОЛЬКО после проверки свежей страховочной копии и отсутствия чужих транзакций.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='5min';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
 IF (SELECT count(*) FROM customers)<>3 OR (SELECT count(*) FROM products)<>3
 OR (SELECT count(*) FROM orders)<>3 OR (SELECT count(*) FROM order_items)<>4
 OR (SELECT count(*) FROM audit_log)<>0 OR (SELECT count(*) FROM price_history)<>0
 THEN RAISE EXCEPTION 'Набор отличается от принятой ЛР5; наполнение остановлено'; END IF;
END $$;
-- 0. Очистка.
--    TRUNCATE удаляет все строки 4 таблиц.
--    RESTART IDENTITY сбрасывает счётчики id: генератор ниже рассчитывает,
--    что id идут подряд с 1.
--    CASCADE очищает также таблицы, которые ссылаются на эти по FK.
TRUNCATE order_items, orders, products, customers RESTART IDENTITY CASCADE;
 
-- 1. Фиксированное зерно генератора random().
--    Одинаковое зерно -> одинаковая последовательность случайных чисел
--    -> у всех студентов одинаковые данные и сопоставимые планы.
--    Действует до конца сеанса. Скрипт выполнять целиком, в одном сеансе.
SELECT setseed(0.42);
 
-- 2. Клиенты: 20 000 строк.
--    generate_series(1, 20000) - источник 20 000 строк, g - номер строки.
--    email уникален (c1@..., c2@...) - так требует ограничение UNIQUE.
--    Регион: с вероятностью 5 % - 'MSK', иначе один из 4 регионов поровну.
--    Малая доля MSK нужна, чтобы фильтр region = 'MSK' был селективным
--    и индекс по region давал эффект.
INSERT INTO customers (name, email, region)
SELECT 'Клиент ' || g, 'c' || g || '@example.com',
       CASE WHEN random() < 0.05 THEN 'MSK'
            ELSE (ARRAY['SPB','NSK','EKB','KZN'])[1 + floor(random()*4)::int] END
FROM generate_series(1, 20000) g;
 
-- 3. Товары: 1 000 строк.
--    Цена 100..10 000, остаток 0..499.
--    Значения удовлетворяют CHECK (price > 0, stock_qty >= 0).
INSERT INTO products (name, price, stock_qty)
SELECT 'Товар ' || g,
       round((100 + random()*9900)::numeric, 2),
       floor(random()*500)::int
FROM generate_series(1, 1000) g;
 
-- 4. Заказы: 200 000 строк.
--    customer_id: случайный id из диапазона min(id) .. min(id) + 19 999.
--      Подзапрос (SELECT min(id) ...) выполняется 1 раз, random() - для каждой строки.
--    status: один из 5 значений, разрешённых CHECK-ограничением, поровну (по 20 %).
--    created_at: случайный момент за последние 2 года (730 дней).
--      За последние 30 дней попадает ~ 30/730 ~ 4 % заказов -
--      фильтр по дате селективный, индекс по created_at даёт эффект.
INSERT INTO orders (customer_id, status, total_amount, created_at)
SELECT (SELECT min(id) FROM customers) + floor(random()*20000)::int,
       (ARRAY['pending','processing','shipped','delivered','cancelled'])[1 + floor(random()*5)::int],
       round((random()*10000)::numeric, 2),
       now() - random() * interval '730 days'
FROM generate_series(1, 200000);
 
-- 5. Позиции заказов: 600 000 строк (по 3 на заказ).
--    FROM orders o, generate_series(1, 3) - декартово произведение:
--    каждый заказ повторяется 3 раза.
--    product_id - случайный товар, quantity 1..5, цена 1..5 000
--    (минимум 1 - чтобы округление не дало 0 и не нарушило CHECK unit_price > 0).
--    Самый долгий шаг: для каждой строки проверяются 2 внешних ключа.
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT o.id,
       (SELECT min(id) FROM products) + floor(random()*1000)::int,
       1 + floor(random()*5)::int,
       round((1 + random()*4999)::numeric, 2)
FROM orders o, generate_series(1, 3);
 
-- 6. Обновить статистику всех таблиц.
--    Без ANALYZE планировщик не знает о новом объёме и распределении данных,
--    оценки rows в планах будут неверными.
ANALYZE;
COMMIT;
-- END seed
-- BEGIN final_checks
SELECT clock_timestamp() AS measured_at,current_database(),current_user,version();
SELECT 'customers' AS table_name,count(*) AS rows FROM customers
UNION ALL SELECT 'products',count(*) FROM products
UNION ALL SELECT 'orders',count(*) FROM orders
UNION ALL SELECT 'order_items',count(*) FROM order_items
UNION ALL SELECT 'audit_log',count(*) FROM audit_log
UNION ALL SELECT 'price_history',count(*) FROM price_history;
SELECT count(*) AS orphan_items FROM order_items i LEFT JOIN orders o ON o.id=i.order_id WHERE o.id IS NULL;
SELECT count(*) AS invalid_indexes FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid
WHERE c.relnamespace='public'::regnamespace AND (NOT i.indisvalid OR NOT i.indisready);
SELECT count(*) AS constraints,count(*) FILTER(WHERE NOT convalidated) AS unvalidated
FROM pg_constraint WHERE connamespace='public'::regnamespace;
SELECT relname,relrowsecurity,relforcerowsecurity FROM pg_class WHERE oid IN ('customers'::regclass,'orders'::regclass);
SELECT count(*) AS policies FROM pg_policies WHERE schemaname='public';
SELECT name,setting,pending_restart FROM pg_settings WHERE name IN
('shared_preload_libraries','work_mem','hash_mem_multiplier','max_parallel_workers_per_gather',
'log_min_duration_statement','log_line_prefix','log_lock_waits','logging_collector','lc_messages',
'archive_mode','archive_command','archive_timeout','wal_level');
SELECT extname,extversion FROM pg_extension WHERE extname='pg_stat_statements';
SELECT count(*) FROM pg_stat_statements;
SELECT pid,application_name,state,xact_start,wait_event_type,wait_event FROM pg_stat_activity
WHERE datname='eshop' AND pid<>pg_backend_pid() AND (xact_start IS NOT NULL OR state LIKE 'idle in transaction%');
SELECT archived_count,failed_count,last_archived_wal,last_archived_time FROM pg_stat_archiver;
SELECT pg_current_logfile();
SELECT rolname,has_table_privilege(rolname,'public.orders','SELECT') AS select_orders
FROM pg_roles WHERE rolname='app_backend';
-- END final_checks
