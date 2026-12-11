-- ЛР9. Выполнять отдельные именованные блоки на указанном этапе, не весь файл.
-- По умолчанию: postgres, прямое TLS-подключение к eshop:5432.
-- Этапы (каждый блок запускать отдельно, с остановкой клиента при SQL-ошибке):
-- До/после миграций: identity, fingerprints, catalog, security, archive_status.
-- После baseline: history; после V002: categories; после V003: promo,
-- constraints_smoke; после R: summary; после V004: loyalty, loyalty_smoke.
-- Итог: final_counts, final_integrity, audit_proof.
-- analyst_probe / analyst_no_region: отдельные новые соединения postgres,
-- SET LOCAL ROLE внутри блока; analyst_no_region — без установленного региона.
-- backend_probe: независимые подключения app_backend на 5432 и 6432.
-- restore_extension_acl, failed_v004, test_cleanup_guard: только учебная
-- eshop_lab9_test на соответствующем этапе; не запускать их в основной eshop.
-- pool_admin: только виртуальная БД pgbouncer, роль pgbouncer_admin, порт 6432.
-- В psql использовать -X -v ON_ERROR_STOP=1; завершение клиента при ошибке
-- откатит незавершённую транзакцию. В GUI при неожиданной ошибке — ROLLBACK.

-- BEGIN identity
SELECT version(), current_database(), session_user, current_user,
       pg_get_userbyid(datdba) AS owner, pg_database_size(oid) AS bytes
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_stat_ssl WHERE pid=pg_backend_pid();
SELECT to_regclass('public.categories'), to_regclass('public.promo_codes'),
       to_regclass('public.orders_summary'), to_regclass('public.flyway_schema_history');
-- END identity

-- BEGIN restore_extension_acl
-- Только проверочная eshop_lab9_test после pg_restore: pg_dump не включает
-- пользовательские GRANT на эти объекты расширения. Основную eshop не менять.
DO $$ BEGIN
 IF current_database()<>'eshop_lab9_test' THEN
  RAISE EXCEPTION 'Дополнение ACL разрешено только в eshop_lab9_test';
 END IF;
END $$;
GRANT SELECT ON public.pg_stat_statements,public.pg_stat_statements_info TO eshop_readonly,eshop_report;
GRANT SELECT,INSERT,UPDATE ON public.pg_stat_statements,public.pg_stat_statements_info TO eshop_manager;
-- END restore_extension_acl

-- BEGIN fingerprints
-- Отпечатки исходных столбцов; новые столбцы миграций исключены.
SELECT 'customers' AS object, count(*) AS rows,
 md5(string_agg(md5((to_jsonb(t)-'loyalty_points')::text),'' ORDER BY id)) AS fingerprint FROM customers t
UNION ALL SELECT 'products',count(*),md5(string_agg(md5((to_jsonb(t)-'category_id')::text),'' ORDER BY id)) FROM products t
UNION ALL SELECT 'orders',count(*),md5(string_agg(md5((to_jsonb(t)-'promo_code_id')::text),'' ORDER BY id)) FROM orders t
UNION ALL SELECT 'order_items',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM order_items t
UNION ALL SELECT 'audit_log',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM audit_log t
UNION ALL SELECT 'price_history',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM price_history t ORDER BY 1;
SELECT count(*) AS customers, count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked,
 count(*) FILTER(WHERE phone IS DISTINCT FROM '***') AS clear_phones,
 md5(string_agg(encode(phone_encrypted,'hex'),'' ORDER BY id)) AS ciphertext_md5 FROM customers;
SELECT status,count(*) FROM orders GROUP BY status ORDER BY status;
-- END fingerprints

-- BEGIN catalog
SELECT c.relname,i.relname AS index_name,x.indisvalid,x.indisready,pg_get_indexdef(i.oid)
FROM pg_index x JOIN pg_class c ON c.oid=x.indrelid JOIN pg_class i ON i.oid=x.indexrelid
JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' ORDER BY c.relname,i.relname;
SELECT conrelid::regclass,conname,contype,convalidated,pg_get_constraintdef(oid)
FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conrelid::regclass::text,conname;
SELECT schemaname,tablename,policyname,roles,cmd,qual,with_check FROM pg_policies ORDER BY tablename,policyname;
SELECT relname,relrowsecurity,relforcerowsecurity,reloptions,
 ARRAY(SELECT a::text FROM unnest(relacl) a ORDER BY 1) AS acl FROM pg_class
WHERE relnamespace='public'::regnamespace AND relkind IN ('r','v','S') ORDER BY relname;
SELECT rolname,rolsuper,rolinherit,rolcreaterole,rolcreatedb,rolcanlogin,rolreplication,rolbypassrls,rolconfig
FROM pg_roles ORDER BY rolname;
SELECT pg_get_userbyid(roleid) AS role,pg_get_userbyid(member) AS member,admin_option
FROM pg_auth_members ORDER BY 1,2;
SELECT defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl FROM pg_default_acl ORDER BY 1,2,3;
SELECT extname,extversion FROM pg_extension ORDER BY extname;
-- END catalog

-- BEGIN security
SELECT name,setting,pending_restart FROM pg_settings WHERE name IN
('shared_preload_libraries','ssl','ssl_cert_file','ssl_key_file','listen_addresses','password_encryption',
 'pgaudit.log','pgaudit.role','pgaudit.log_parameter','logging_collector','log_min_duration_statement',
 'log_lock_waits','log_line_prefix','archive_mode','archive_command','archive_timeout','wal_level',
 'work_mem','enable_seqscan') ORDER BY name;
SELECT * FROM pg_stat_archiver;
SELECT line_number,type,database,user_name,address,auth_method,error FROM pg_hba_file_rules ORDER BY line_number;
SELECT pid,usename,application_name,state,xact_start,wait_event_type,wait_event,pg_blocking_pids(pid)
FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid()
AND (state LIKE 'idle in transaction%' OR wait_event_type='Lock');
-- END security

-- BEGIN history
SELECT installed_rank,version,description,type,script,checksum,installed_by,installed_on,execution_time,success
FROM public.flyway_schema_history ORDER BY installed_rank;
-- END history

-- BEGIN categories
SELECT c.id,c.name,count(p.id) AS products FROM categories c LEFT JOIN products p ON p.category_id=c.id GROUP BY c.id,c.name ORDER BY c.id;
SELECT count(*) FILTER(WHERE category_id IS NULL) AS missing,
 count(*) FILTER(WHERE category_id IS DISTINCT FROM CASE WHEN price>=5000 THEN 1 WHEN price>=1000 THEN 2 ELSE 3 END) AS wrong_category FROM products;
SELECT p.name,c.name AS category FROM products p JOIN categories c ON c.id=p.category_id ORDER BY p.id LIMIT 10;
SELECT obj_description('categories'::regclass,'pg_class');
-- END categories

-- BEGIN promo
SELECT * FROM promo_codes ORDER BY id;
SELECT count(*) AS orders,count(promo_code_id) AS with_promo FROM orders;
SELECT column_name,data_type,is_nullable,column_default FROM information_schema.columns
WHERE table_schema='public' AND ((table_name='orders' AND column_name='promo_code_id') OR table_name='promo_codes') ORDER BY table_name,ordinal_position;
SELECT conrelid::regclass,conname,convalidated,pg_get_constraintdef(oid) FROM pg_constraint
WHERE conrelid IN ('promo_codes'::regclass,'orders'::regclass) ORDER BY 1,2;
-- END promo

-- BEGIN constraints_smoke
-- После V003. Исключения изолированы подблоками; при неожиданном успехе
-- внешний клиент должен прервать соединение/сделать ROLLBACK. Последовательности
-- не расходуются: у тестовых строк явные отрицательные id.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='15s';
DO $$
DECLARE
 v_order_id public.orders.id%TYPE;
 v_rows bigint;
 v_state text;
 v_constraint text;
BEGIN
 IF EXISTS(SELECT 1 FROM promo_codes WHERE id=-900001 OR code='LAB9_SMOKE')
 OR EXISTS(SELECT 1 FROM orders WHERE id=-900001) THEN RAISE EXCEPTION 'Конфликт тестовых id'; END IF;
 -- Выбрать и заблокировать реальный заказ до конца теста, не предполагая id=1.
 SELECT id INTO v_order_id FROM public.orders ORDER BY id LIMIT 1 FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Нет существующего заказа для проверки FK'; END IF;
 IF NOT EXISTS(SELECT 1 FROM customers) THEN RAISE EXCEPTION 'Нет клиента для smoke-test'; END IF;
 IF NOT EXISTS(SELECT 1 FROM promo_codes WHERE code='WELCOME10') THEN
  RAISE EXCEPTION 'Нет исходного WELCOME10 для проверки UNIQUE';
 END IF;
 BEGIN
  INSERT INTO promo_codes(id,code,discount_pct) VALUES(-900001,'WELCOME10',10);
  RAISE EXCEPTION 'UNIQUE не сработал';
 EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'UNIQUE: SQLSTATE 23505'; END;
 BEGIN
  INSERT INTO promo_codes(id,code,discount_pct) VALUES(-900001,'LAB9_SMOKE',0);
  RAISE EXCEPTION 'CHECK не сработал';
 EXCEPTION WHEN check_violation THEN RAISE NOTICE 'CHECK: SQLSTATE 23514'; END;
 -- Родитель с тестовым id должен отсутствовать непосредственно перед UPDATE.
 IF EXISTS(SELECT 1 FROM promo_codes WHERE id=-900001) THEN
  RAISE EXCEPTION 'Тестовый id промокода занят';
 END IF;
 BEGIN
  UPDATE public.orders SET promo_code_id=-900001 WHERE id=v_order_id;
  GET DIAGNOSTICS v_rows=ROW_COUNT;
  IF v_rows<>1 THEN RAISE EXCEPTION 'UPDATE затронул % строк вместо одной',v_rows; END IF;
  RAISE EXCEPTION 'FOREIGN KEY не сработал';
 EXCEPTION WHEN foreign_key_violation THEN
  GET STACKED DIAGNOSTICS v_state=RETURNED_SQLSTATE,v_constraint=CONSTRAINT_NAME;
  RAISE NOTICE 'FOREIGN KEY: SQLSTATE %, order_id=%, constraint=%',v_state,v_order_id,v_constraint;
 END;
END $$;
INSERT INTO promo_codes(id,code,discount_pct) VALUES(-900001,'LAB9_SMOKE',15);
INSERT INTO orders(id,customer_id,total_amount,promo_code_id)
SELECT -900001,id,100,-900001 FROM customers ORDER BY id LIMIT 1;
SELECT p.code,p.discount_pct,p.is_active,o.total_amount FROM orders o
JOIN promo_codes p ON p.id=o.promo_code_id WHERE o.id=-900001;
ROLLBACK;
SELECT count(*) AS test_rows_remaining FROM orders WHERE id=-900001;
SELECT count(*) AS test_promos_remaining FROM promo_codes WHERE id=-900001 OR code='LAB9_SMOKE';
-- END constraints_smoke

-- BEGIN loyalty_smoke
-- После V004: DEFAULT 0 не означает NOT NULL; NULL разрешён оригиналом.
BEGIN;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM customers WHERE id=-900001 OR email='lab9-default@example.invalid') THEN
  RAISE EXCEPTION 'Конфликт тестового клиента';
 END IF;
END $$;
INSERT INTO customers(id,name,email,region,phone)
VALUES(-900001,'Учебная проверка DEFAULT','lab9-default@example.invalid','MSK','***')
RETURNING id,loyalty_points;
UPDATE customers SET loyalty_points=NULL WHERE id=-900001 RETURNING id,loyalty_points;
ROLLBACK;
SELECT count(*) AS test_customers_remaining FROM customers WHERE id=-900001;
-- END loyalty_smoke

-- BEGIN summary
SELECT reloptions,pg_get_viewdef(oid,true) FROM pg_class WHERE oid='orders_summary'::regclass;
SELECT count(*) AS groups,sum(order_count) AS orders,sum(total_revenue) AS revenue FROM orders_summary;
WITH expected AS (SELECT c.name AS customer_name,c.region,o.status,count(*) AS order_count,sum(o.total_amount) AS total_revenue
 FROM customers c JOIN orders o ON o.customer_id=c.id GROUP BY c.name,c.region,o.status),
 delta AS ((SELECT * FROM expected EXCEPT ALL SELECT * FROM orders_summary)
 UNION ALL (SELECT * FROM orders_summary EXCEPT ALL SELECT * FROM expected)) SELECT count(*) AS differences FROM delta;
-- END summary

-- BEGIN loyalty
SELECT column_name,data_type,is_nullable,column_default FROM information_schema.columns
WHERE table_schema='public' AND table_name='customers' AND column_name='loyalty_points';
SELECT count(*) AS customers,count(*) FILTER(WHERE loyalty_points=0) AS zero_points,
 count(*) FILTER(WHERE loyalty_points IS NULL) AS null_points,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked FROM customers;
-- END loyalty

-- BEGIN failed_v004
-- Только отдельная учебная eshop_lab9_test после ошибочного migrate.
SELECT current_database();
SELECT version,script,success FROM flyway_schema_history WHERE script='V004__add_customer_loyalty_points.sql';
SELECT count(*) AS loyalty_columns FROM information_schema.columns
WHERE table_schema='public' AND table_name='customers' AND column_name='loyalty_points';
-- END failed_v004

-- BEGIN final_counts
SELECT current_database() AS database,current_user AS role,t.* FROM (
SELECT 'customers' AS table_name,count(*) AS rows FROM customers
UNION ALL SELECT 'products',count(*) FROM products
UNION ALL SELECT 'orders',count(*) FROM orders
UNION ALL SELECT 'order_items',count(*) FROM order_items
UNION ALL SELECT 'audit_log',count(*) FROM audit_log
UNION ALL SELECT 'price_history',count(*) FROM price_history
UNION ALL SELECT 'categories',count(*) FROM categories
UNION ALL SELECT 'promo_codes',count(*) FROM promo_codes
UNION ALL SELECT 'flyway_schema_history',count(*) FROM flyway_schema_history
) t ORDER BY table_name;
-- END final_counts

-- BEGIN backend_probe
-- Независимые подключения app_backend:5432 и app_backend:6432, sslmode=verify-full.
SELECT current_database(),session_user,current_user,count(*) AS visible_orders FROM orders;
SELECT ssl,version,cipher FROM pg_stat_ssl WHERE pid=pg_backend_pid();
-- END backend_probe

-- BEGIN analyst_probe
-- Учебная проверка SET ROLE; session_user остаётся postgres, current_user — аналитик.
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region='MSK';
SELECT session_user,current_user,region,count(*) FROM customers GROUP BY region;
SELECT * FROM orders_summary LIMIT 3;
WITH expected AS (SELECT c.name AS customer_name,c.region,o.status,count(*) AS order_count,sum(o.total_amount) AS total_revenue
 FROM customers c JOIN orders o ON o.customer_id=c.id GROUP BY c.name,c.region,o.status),
 delta AS ((SELECT * FROM expected EXCEPT ALL SELECT * FROM orders_summary)
 UNION ALL (SELECT * FROM orders_summary EXCEPT ALL SELECT * FROM expected))
SELECT count(*) AS analyst_summary_differences FROM delta;
SELECT DISTINCT region FROM orders_summary;
ROLLBACK;
-- END analyst_probe

-- BEGIN analyst_no_region
-- Новое независимое соединение без ранее заданного app.current_region.
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SELECT count(*) AS customers_without_region FROM customers;
SELECT count(*) AS summary_without_region FROM orders_summary;
ROLLBACK;
-- END analyst_no_region

-- BEGIN final_integrity
SELECT count(*) AS indexes,count(*) FILTER(WHERE indisvalid AND indisready) AS valid_ready FROM pg_index i
JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace;
SELECT count(*) AS constraints,count(*) FILTER(WHERE convalidated) AS validated FROM pg_constraint
WHERE connamespace='public'::regnamespace;
SELECT count(*) AS rls_policies FROM pg_policies WHERE schemaname='public';
SELECT relname,relrowsecurity,relforcerowsecurity,reloptions FROM pg_class
WHERE oid IN ('customers'::regclass,'orders'::regclass,'orders_summary'::regclass);
SELECT sequencename,last_value,increment_by FROM pg_sequences WHERE schemaname='public' ORDER BY sequencename;
SELECT count(*) AS orphan_categories FROM products p LEFT JOIN categories c ON c.id=p.category_id WHERE c.id IS NULL;
SELECT count(*) AS orphan_promos FROM orders o LEFT JOIN promo_codes p ON p.id=o.promo_code_id WHERE o.promo_code_id IS NOT NULL AND p.id IS NULL;
SELECT count(*) AS test_objects FROM pg_class WHERE relnamespace='public'::regnamespace AND relname='audit_test_table';
SELECT count(*) AS test_clients FROM customers WHERE id=-900001;
SELECT count(*) AS test_promos FROM promo_codes WHERE id=-900001 OR code='LAB9_SMOKE';
-- END final_integrity

-- BEGIN audit_proof
-- Доступ postgres к действующему журналу; извлекаются только несекретные DDL этой работы.
-- binary escape сохраняет ASCII-фрагменты при наличии старых строк иной кодировки.
WITH log AS (SELECT encode(pg_read_binary_file(pg_current_logfile()),'escape') AS content)
SELECT line FROM log, LATERAL regexp_split_to_table(content,E'\n') AS line
WHERE line LIKE '%AUDIT:%' AND line LIKE '%app=lab09_flyway%'
AND (line LIKE '%CREATE VIEW%' OR line LIKE '%ALTER TABLE%' OR line LIKE '%CREATE TABLE%')
ORDER BY line DESC LIMIT 8;
SELECT count(*) AS eshop_statements FROM pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database());
-- END audit_proof

-- BEGIN archive_status
SELECT archived_count,last_archived_wal,last_archived_time,failed_count FROM pg_stat_archiver;
-- END archive_status

-- BEGIN test_cleanup_guard
-- Перед удалением только созданной в ЛР9 проверочной БД штатной утилитой dropdb.
-- Не завершать посторонние соединения принудительно; при false остановиться.
SELECT current_database()='eshop_lab9_test'
 AND (SELECT pg_get_userbyid(datdba)='postgres' FROM pg_database WHERE datname=current_database())
 AND NOT EXISTS(SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid()) AS safe_own_test_database;
-- END test_cleanup_guard

-- BEGIN pool_admin
-- Административная консоль PgBouncer, не SQL PostgreSQL.
SHOW CONFIG;
SHOW POOLS;
SHOW CLIENTS;
SHOW SERVERS;
-- END pool_admin
