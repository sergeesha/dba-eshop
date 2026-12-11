-- ЛР10. Запускать по именованным блокам, не целиком.
-- По умолчанию postgres, eshop:5432, TLS verify-full. Блоки диагностики READ ONLY.
-- history_harden: точечный REVOKE только истории; write_smoke: только копия и ROLLBACK.
-- pool_admin: отдельная консоль pgbouncer:6432 под pgbouncer_admin.

-- BEGIN fingerprints
-- До/после всех этапов. full_name нормализуется к логическому старому name.
SELECT 'customers' AS object,count(*) AS rows,
 md5(string_agg(md5(((to_jsonb(t)-'full_name') || jsonb_build_object('name',coalesce(to_jsonb(t)->'full_name',to_jsonb(t)->'name')))::text),'' ORDER BY id)) AS fingerprint FROM customers t
UNION ALL SELECT 'products',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM products t
UNION ALL SELECT 'orders',count(*),md5(string_agg(md5((to_jsonb(t)-'manager_id'-'confirmed_at')::text),'' ORDER BY id)) FROM orders t
UNION ALL SELECT 'order_items',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM order_items t
UNION ALL SELECT 'audit_log',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM audit_log t
UNION ALL SELECT 'price_history',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM price_history t
UNION ALL SELECT 'categories',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM categories t
UNION ALL SELECT 'promo_codes',count(*),md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY id)) FROM promo_codes t ORDER BY 1;
SELECT count(*) AS customers,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked,
 md5(string_agg(encode(phone_encrypted,'hex'),'' ORDER BY id)) AS ciphertext_md5,
 md5(string_agg(coalesce(to_jsonb(t)->>'full_name',to_jsonb(t)->>'name'),E'\n' ORDER BY id)) AS names_md5 FROM customers t;
SELECT status,count(*) FROM orders GROUP BY status ORDER BY status;
SELECT c.name,count(p.id) FROM categories c LEFT JOIN products p ON p.category_id=c.id GROUP BY c.id,c.name ORDER BY c.id;
-- END fingerprints

-- BEGIN maintenance_metrics
SELECT pg_database_size(current_database()) AS database_bytes;
SELECT s.relname,s.n_live_tup,s.n_dead_tup,
 round(100.0*s.n_dead_tup/nullif(s.n_live_tup+s.n_dead_tup,0),2) AS dead_pct,
 pg_relation_size(s.relid) AS heap_bytes,pg_total_relation_size(s.relid) AS total_bytes,
 s.last_analyze,s.last_autoanalyze,s.last_vacuum,s.last_autovacuum,s.autovacuum_count
FROM pg_stat_user_tables s ORDER BY s.relname;
SELECT blks_hit,blks_read,round(100.0*blks_hit/nullif(blks_hit+blks_read,0),2) AS cache_hit_pct,stats_reset FROM pg_stat_database WHERE datname=current_database();
SELECT state,count(*) FROM pg_stat_activity WHERE datname=current_database() AND backend_type='client backend' GROUP BY state ORDER BY state;
SELECT pid,usename,application_name,state,clock_timestamp()-xact_start AS xact_age,wait_event_type,wait_event
FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid()
AND (state LIKE 'idle in transaction%' OR wait_event_type='Lock');
-- END maintenance_metrics

-- BEGIN compact_metrics
-- После обслуживания: компактный вывод для настоящего кадра консоли.
SELECT pg_database_size(current_database()) AS database_bytes;
SELECT relname,n_live_tup,n_dead_tup,pg_total_relation_size(relid) AS total_bytes
FROM pg_stat_user_tables ORDER BY relname;
-- END compact_metrics

-- BEGIN structure
SELECT t.relname,a.attname,format_type(a.atttypid,a.atttypmod) AS type,a.attnotnull,pg_get_expr(d.adbin,d.adrelid) AS default_value,
 col_description(t.oid,a.attnum) AS comment,a.attacl
FROM pg_attribute a JOIN pg_class t ON t.oid=a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
WHERE t.relnamespace='public'::regnamespace AND t.relkind IN ('r','v') AND a.attnum>0 AND NOT a.attisdropped ORDER BY t.relname,a.attnum;
SELECT reloptions,relacl,obj_description(oid),pg_get_viewdef(oid,true) FROM pg_class WHERE oid='orders_summary'::regclass;
SELECT count(*) AS indexes,count(*) FILTER(WHERE i.indisvalid AND i.indisready) AS valid_ready FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace;
SELECT count(*) AS constraints,count(*) FILTER(WHERE convalidated) AS validated FROM pg_constraint WHERE connamespace='public'::regnamespace;
SELECT count(*) AS policies FROM pg_policies WHERE schemaname='public';
-- END structure

-- BEGIN analyst_region
-- Отдельное новое соединение postgres, после V008; SET ROLE не меняет session_user.
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region='MSK';
SELECT session_user,current_user,region,count(*) AS customers,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked FROM customers GROUP BY region;
SELECT count(*) AS visible_orders FROM orders;
SELECT count(*) AS visible_summary FROM orders_summary;
ROLLBACK;
-- END analyst_region

-- BEGIN analyst_no_region
-- Другое новое соединение без app.current_region, не тот же GUI-сеанс.
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SELECT count(*) AS customers_without_region FROM customers;
SELECT count(*) AS summary_without_region FROM orders_summary;
ROLLBACK;
-- END analyst_no_region

-- BEGIN role_privileges
SELECT r.rolname,c.relname,has_table_privilege(r.oid,c.oid,'SELECT') AS sel,
 has_table_privilege(r.oid,c.oid,'INSERT') AS ins,has_table_privilege(r.oid,c.oid,'UPDATE') AS upd,
 has_table_privilege(r.oid,c.oid,'DELETE') AS del
FROM pg_roles r CROSS JOIN pg_class c WHERE r.rolname IN ('eshop_readonly','eshop_app','eshop_report','eshop_manager','eshop_auditor')
AND c.relnamespace='public'::regnamespace AND c.relname IN ('customers','products','orders','order_items','audit_log','price_history','categories','promo_codes','orders_summary','flyway_schema_history') ORDER BY r.rolname,c.relname;
SELECT has_column_privilege('analyst_ivanova','customers','full_name','SELECT') AS analyst_full_name,
 has_column_privilege('app_backend','orders','manager_id','INSERT') AS app_manager,
 has_column_privilege('app_backend','orders','confirmed_at','INSERT') AS app_confirmed;
-- END role_privileges

-- BEGIN cleanup_guard
-- Только перед удалением собственной проверочной eshop_lab10_test утилитой dropdb.
SELECT current_database()='eshop_lab10_test'
AND (SELECT pg_get_userbyid(datdba)='postgres' FROM pg_database WHERE datname=current_database())
AND NOT EXISTS(SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid()) AS safe_own_test_database;
-- END cleanup_guard

-- BEGIN identity
SELECT version(), current_database(), session_user, current_user,
       pg_get_userbyid(datdba) AS owner, pg_database_size(oid) AS bytes
FROM pg_database WHERE datname=current_database();
SELECT * FROM pg_stat_ssl WHERE pid=pg_backend_pid();
SELECT to_regclass('public.categories'), to_regclass('public.promo_codes'),
       to_regclass('public.orders_summary'), to_regclass('public.flyway_schema_history');
-- END identity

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
-- Одна явная транзакция закрепляет backend на время проверки в transaction pooling.
BEGIN READ ONLY;
SELECT current_database(),session_user,current_user,pg_backend_pid() AS backend_pid,
       (SELECT count(*) FROM public.orders) AS visible_orders,s.ssl,s.version,s.cipher
FROM pg_stat_ssl s WHERE s.pid=pg_backend_pid();
COMMIT;
-- pg_stat_ssl за PgBouncer описывает участок PgBouncer -> PostgreSQL.
-- Клиентский TLS дополнительно подтверждается libpq sslmode=verify-full (и \conninfo).
-- END backend_probe

-- BEGIN pool_admin
-- Административная консоль PgBouncer, не SQL PostgreSQL.
SHOW CONFIG;
SHOW POOLS;
SHOW CLIENTS;
SHOW SERVERS;
-- END pool_admin

-- BEGIN archive_status
SELECT archived_count,last_archived_wal,last_archived_time,failed_count FROM pg_stat_archiver;
-- END archive_status

-- BEGIN history_privileges
-- postgres, eshop; до и после history_harden. Только чтение, историю не менять.
WITH names(name) AS (VALUES ('postgres'),('eshop_manager'),('manager_smirnov'),
 ('eshop_readonly'),('eshop_report'),('analyst_ivanova'),('analyst_petrov'),
 ('eshop_app'),('app_backend'))
SELECT n.name,
 has_table_privilege(n.name,'public.flyway_schema_history','SELECT') AS sel,
 has_table_privilege(n.name,'public.flyway_schema_history','INSERT') AS ins,
 has_table_privilege(n.name,'public.flyway_schema_history','UPDATE') AS upd,
 has_table_privilege(n.name,'public.flyway_schema_history','DELETE') AS del,
 has_table_privilege(n.name,'public.flyway_schema_history','TRUNCATE') AS trunc
FROM names n
UNION ALL
SELECT 'PUBLIC',
 coalesce(bool_or(privilege_type='SELECT'),false),coalesce(bool_or(privilege_type='INSERT'),false),
 coalesce(bool_or(privilege_type='UPDATE'),false),coalesce(bool_or(privilege_type='DELETE'),false),
 coalesce(bool_or(privilege_type='TRUNCATE'),false)
FROM pg_class c CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
WHERE c.oid='public.flyway_schema_history'::regclass AND a.grantee=0 ORDER BY 1;
SELECT c.relname,c.relowner::regrole AS owner,
 CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
 a.grantor::regrole, a.privilege_type,a.is_grantable
FROM pg_class c CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
WHERE c.oid='public.flyway_schema_history'::regclass ORDER BY grantee,privilege_type;
SELECT m.roleid::regrole AS granted_role,m.member::regrole AS member,
 m.inherit_option,m.set_option,m.admin_option FROM pg_auth_members m
ORDER BY m.roleid::regrole::text,m.member::regrole::text;
SELECT defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl
FROM pg_default_acl ORDER BY 1,2,3;
-- Отдельные привилегии столбцов тоже могут разрешать INSERT/UPDATE.
SELECT a.attname,a.attacl FROM pg_attribute a
WHERE a.attrelid='public.flyway_schema_history'::regclass AND a.attnum>0
 AND NOT a.attisdropped AND a.attacl IS NOT NULL;
-- END history_privileges

-- BEGIN history_harden
-- Только postgres -> eshop, после изучения history_privileges. Не запускать весь файл.
-- В этой конфигурации источник записи -- eshop_manager; manager_smirnov наследует его.
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN
  RAISE EXCEPTION 'Требуется postgres и основная учебная eshop'; END IF;
 IF (SELECT relowner FROM pg_class WHERE oid='public.flyway_schema_history'::regclass)
    <> (SELECT oid FROM pg_roles WHERE rolname='postgres') THEN
  RAISE EXCEPTION 'Неожиданный владелец истории'; END IF;
END $$;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE ON public.flyway_schema_history FROM eshop_manager;
-- Проверить все обычные роли, а не только прямой ACL manager_smirnov.
DO $$ DECLARE r record; BEGIN
 FOR r IN SELECT rolname FROM pg_roles WHERE rolname IN
 ('eshop_manager','manager_smirnov','eshop_readonly','eshop_report',
  'analyst_ivanova','analyst_petrov','eshop_app','app_backend') LOOP
  IF has_table_privilege(r.rolname,'public.flyway_schema_history','INSERT,UPDATE,DELETE,TRUNCATE')
     OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid='public.flyway_schema_history'::regclass
       AND a.attnum>0 AND NOT a.attisdropped
       AND has_column_privilege(r.rolname,a.attrelid,a.attnum,'INSERT,UPDATE')) THEN
   RAISE EXCEPTION 'У % остались эффективные права записи; изменения откатываются',r.rolname;
  END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a
  WHERE c.oid='public.flyway_schema_history'::regclass AND a.grantee=0
    AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE')) THEN
  RAISE EXCEPTION 'Обнаружены права записи PUBLIC'; END IF;
END $$;
COMMIT;
-- DEFAULT PRIVILEGES, членство, предметные таблицы и строки истории не изменяются.
-- END history_harden

-- BEGIN analyst_membership
-- postgres, eshop. Применимость RLS определяется членством, а не одним GRANT SELECT.
SELECT r.rolname,r.rolinherit,
 pg_has_role(r.oid,'eshop_readonly','MEMBER') AS readonly_member,
 pg_has_role(r.oid,'eshop_readonly','USAGE') AS readonly_inherited,
 pg_has_role(r.oid,'eshop_report','MEMBER') AS report_member,
 pg_has_role(r.oid,'eshop_report','USAGE') AS report_inherited
FROM pg_roles r WHERE rolname IN ('eshop_readonly','eshop_report','analyst_ivanova','analyst_petrov') ORDER BY 1;
SELECT policyname,tablename,roles,cmd,qual,with_check FROM pg_policies
WHERE schemaname='public' AND tablename IN ('customers','orders') ORDER BY tablename,policyname;
SELECT region,count(*) FROM customers GROUP BY region ORDER BY region;
-- END analyst_membership

-- BEGIN analyst_matrix
-- Новое прямое соединение postgres, eshop, БЕЗ app.current_region.
-- Каждый опыт SET LOCAL ROLE/регион завершается ROLLBACK; session_user остаётся postgres.
BEGIN READ ONLY;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region='MSK';
SELECT session_user,current_user,current_setting('app.current_region',true) AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
BEGIN READ ONLY;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region='SPB';
SELECT session_user,current_user,current_setting('app.current_region',true) AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
BEGIN READ ONLY;
SET LOCAL ROLE analyst_ivanova;
SELECT session_user,current_user,nullif(current_setting('app.current_region',true),'') AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
BEGIN READ ONLY;
SET LOCAL ROLE analyst_petrov;
SET LOCAL app.current_region='MSK';
SELECT session_user,current_user,current_setting('app.current_region',true) AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
BEGIN READ ONLY;
SET LOCAL ROLE analyst_petrov;
SET LOCAL app.current_region='SPB';
SELECT session_user,current_user,current_setting('app.current_region',true) AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
BEGIN READ ONLY;
SET LOCAL ROLE analyst_petrov;
SELECT session_user,current_user,nullif(current_setting('app.current_region',true),'') AS region,
 (SELECT count(*) FROM customers) AS customers,(SELECT count(*) FROM orders) AS orders,
 (SELECT count(*) FROM orders_summary) AS summary;
ROLLBACK;
-- END analyst_matrix

-- BEGIN sequence_state
-- postgres; eshop и её проверочная копия. Только чтение last_value/is_called, без nextval.
DO $$ DECLARE r record; v bigint; called boolean; BEGIN
 FOR r IN SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind='S' ORDER BY c.relname LOOP
  EXECUTE format('SELECT last_value,is_called FROM %I.%I',r.nspname,r.relname) INTO v,called;
  RAISE NOTICE 'sequence %: last_value=%, is_called=%',r.relname,v,called;
 END LOOP;
END $$;
-- END sequence_state

-- BEGIN write_preflight
-- postgres, текущая eshop; перед экспериментом в копии. Никаких GRANT ради теста.
SELECT r.rolname,
 has_table_privilege(r.oid,'orders','INSERT') AS insert_orders,
 has_table_privilege(r.oid,'customers','INSERT') AS insert_customers,
 has_sequence_privilege(r.oid,pg_get_serial_sequence('orders','id'),'USAGE') AS sequence_usage,
 has_sequence_privilege(r.oid,pg_get_serial_sequence('orders','id'),'UPDATE') AS sequence_update
FROM pg_roles r WHERE rolname IN ('postgres','app_backend','eshop_app','manager_smirnov') ORDER BY 1;
SELECT conname,pg_get_constraintdef(oid) FROM pg_constraint
WHERE conrelid IN ('orders'::regclass,'customers'::regclass) ORDER BY conrelid,conname;
-- END write_preflight

-- BEGIN write_smoke
-- ТОЛЬКО новая eshop_lab10_test, восстановленная из текущей eshop версии 008.
-- Подключиться напрямую как postgres; psql -X -v ON_ERROR_STOP=1. Выполнить ВЕСЬ блок.
-- SET LOCAL ROLE проверяет полномочия; session_user остаётся postgres, это не отдельный LOGIN.
-- Явные отрицательные id исключают nextval; исходные последовательности не расходуются.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $$ DECLARE customer bigint; BEGIN
 IF current_database()<>'eshop_lab10_test' OR current_user<>'postgres' THEN
  RAISE EXCEPTION 'Разрешена только восстановленная eshop_lab10_test под postgres'; END IF;
 IF (SELECT count(*) FROM orders)<>200000 OR (SELECT max(version::int) FROM flyway_schema_history)<>8 THEN
  RAISE EXCEPTION 'Неожиданное состояние проверочной копии'; END IF;
 SELECT c.id INTO customer FROM customers c ORDER BY c.id LIMIT 1;
 IF customer IS NULL THEN RAISE EXCEPTION 'Нет существующего клиента'; END IF;
 IF EXISTS(SELECT 1 FROM orders WHERE id IN (-10000000010,-10000000011,-10000000012))
 OR EXISTS(SELECT 1 FROM customers WHERE id=-10000000010 OR email='lab10-full-name-check@example.invalid') THEN
  RAISE EXCEPTION 'Конфликт тестовых идентификаторов'; END IF;
 PERFORM set_config('lab10.customer_id',customer::text,true);
END $$;
-- Ожидаемые ошибки ловятся в под-транзакциях, фактический SQLSTATE проверяется.
DO $$ DECLARE st text; col text; BEGIN
 BEGIN
  INSERT INTO orders(id,customer_id,status,total_amount)
  VALUES(-10000000010,current_setting('lab10.customer_id')::bigint,'pending',0);
  RAISE EXCEPTION 'Ожидаемое нарушение NOT NULL не возникло';
 EXCEPTION WHEN not_null_violation THEN
  GET STACKED DIAGNOSTICS st=RETURNED_SQLSTATE,col=COLUMN_NAME;
  IF st<>'23502' OR col<>'manager_id' THEN RAISE; END IF;
  RAISE NOTICE 'Старый INSERT: SQLSTATE %, column=%',st,col;
 END;
 BEGIN
  INSERT INTO orders(id,customer_id,status,total_amount,manager_id)
  VALUES(-10000000010,current_setting('lab10.customer_id')::bigint,'pending',0,0);
  RAISE EXCEPTION 'Ожидаемое нарушение confirmed_at NOT NULL не возникло';
 EXCEPTION WHEN not_null_violation THEN
  GET STACKED DIAGNOSTICS st=RETURNED_SQLSTATE,col=COLUMN_NAME;
  IF st<>'23502' OR col<>'confirmed_at' THEN RAISE; END IF;
  RAISE NOTICE 'Без confirmed_at: SQLSTATE %, column=%',st,col;
 END;
END $$;
-- Актуальный явный список столбцов, положительная проверка под postgres.
INSERT INTO orders(id,customer_id,status,total_amount,created_at,manager_id,confirmed_at)
VALUES(-10000000011,current_setting('lab10.customer_id')::bigint,'delivered',0,
       CURRENT_TIMESTAMP,0,CURRENT_TIMESTAMP);
SELECT current_user,id,status,manager_id,confirmed_at=created_at AS timestamps_match
FROM orders WHERE id=-10000000011;
-- Для app действует SELECT только активных статусов, INSERT WITH CHECK=true;
-- название политики INSERT не следует принимать за ограничение её выражения.
SET LOCAL ROLE app_backend;
INSERT INTO orders(id,customer_id,status,total_amount,created_at,manager_id,confirmed_at)
VALUES(-10000000012,current_setting('lab10.customer_id')::bigint,'pending',0,
       CURRENT_TIMESTAMP,0,CURRENT_TIMESTAMP);
SELECT session_user,current_user,id,status FROM orders WHERE id=-10000000012;
SELECT count(*) AS visible_active_with_test_order FROM orders;
DO $$ BEGIN IF (SELECT count(*) FROM orders WHERE id=-10000000012)<>1 THEN
 RAISE EXCEPTION 'Приложение не видит свой активный заказ'; END IF; END $$;
RESET ROLE;
-- Старое имя колонки больше не поддерживается (ожидается undefined_column).
DO $$ DECLARE st text; BEGIN
 BEGIN
  INSERT INTO customers(id,name,email,region)
  VALUES(-10000000010,'Проверка','lab10-full-name-check@example.invalid','MSK');
  RAISE EXCEPTION 'Старое имя name неожиданно принято';
 EXCEPTION WHEN undefined_column THEN
  GET STACKED DIAGNOSTICS st=RETURNED_SQLSTATE;
  IF st<>'42703' THEN RAISE; END IF;
  RAISE NOTICE 'Старый customers.name: SQLSTATE %',st;
 END;
END $$;
SET LOCAL ROLE manager_smirnov;
INSERT INTO customers(id,full_name,email,phone,region)
VALUES(-10000000010,'Проверка full_name','lab10-full-name-check@example.invalid','***','MSK');
SELECT session_user,current_user,id,full_name FROM customers WHERE id=-10000000010;
ROLLBACK;
-- После отката снова postgres; тестовых записей нет.
SELECT current_user,(SELECT count(*) FROM orders WHERE id IN (-10000000010,-10000000011,-10000000012))
 AS test_orders,(SELECT count(*) FROM customers WHERE id=-10000000010) AS test_customers;
-- Повторить sequence_state и fingerprints, сравнить с состоянием копии до опыта.
-- END write_smoke

-- BEGIN submission_access_matrix
-- Итоговый проект: postgres, eshop:5432, только чтение эффективных прав.
WITH roles AS (SELECT oid,rolname FROM pg_roles WHERE rolname IN
 ('postgres','eshop_readonly','eshop_report','eshop_manager','eshop_app','eshop_auditor',
  'analyst_ivanova','analyst_petrov','manager_smirnov','app_backend'))
SELECT r.rolname,
 has_database_privilege(r.oid,current_database(),'CONNECT') AS connect,
 has_schema_privilege(r.oid,'public','USAGE') AS usage,
 string_agg(c.relname,', ' ORDER BY c.relname) FILTER(WHERE has_table_privilege(r.oid,c.oid,'SELECT')) AS select_tables,
 string_agg(c.relname,', ' ORDER BY c.relname) FILTER(WHERE has_table_privilege(r.oid,c.oid,'INSERT')) AS insert_tables,
 string_agg(c.relname,', ' ORDER BY c.relname) FILTER(WHERE has_table_privilege(r.oid,c.oid,'UPDATE')) AS update_tables,
 string_agg(c.relname,', ' ORDER BY c.relname) FILTER(WHERE has_table_privilege(r.oid,c.oid,'DELETE')) AS delete_tables
FROM roles r CROSS JOIN pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind='r' GROUP BY r.oid,r.rolname ORDER BY r.rolname;
SELECT format('CREATE POLICY %I ON %I.%I FOR %s TO %s USING (%s);',
 policyname,schemaname,tablename,cmd,array_to_string(roles,','),qual) AS actual_policy_sql
FROM pg_policies WHERE schemaname='public' AND policyname='customers_by_region';
SELECT r.rolname,s.relname,has_sequence_privilege(r.oid,s.oid,'USAGE') AS usage
FROM pg_roles r CROSS JOIN pg_class s JOIN pg_namespace n ON n.oid=s.relnamespace
WHERE r.rolname IN ('eshop_app','app_backend','eshop_manager','manager_smirnov')
 AND n.nspname='public' AND s.relkind='S' ORDER BY r.rolname,s.relname;
-- END submission_access_matrix

-- BEGIN submission_monitoring
-- Итоговый срез отделяется от исторических измерений №5. Без сброса статистики.
SELECT relname,n_live_tup,n_dead_tup,
 round(100.0*n_dead_tup/nullif(n_live_tup+n_dead_tup,0),2) AS dead_pct
FROM pg_stat_user_tables WHERE schemaname='public' ORDER BY relname;
SELECT blks_hit,blks_read,round(100.0*blks_hit/nullif(blks_hit+blks_read,0),2) AS cache_hit_pct,
 stats_reset FROM pg_stat_database WHERE datname=current_database();
SELECT state,count(*) FROM pg_stat_activity WHERE datname=current_database()
 AND backend_type='client backend' GROUP BY state ORDER BY state;
SELECT count(*) FILTER(WHERE state LIKE 'idle in transaction%') AS idle_in_transaction,
 count(*) FILTER(WHERE state<>'idle' AND xact_start<clock_timestamp()-interval '5 minutes') AS long_transactions,
 count(*) FILTER(WHERE wait_event_type='Lock') AS lock_waits
FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid();
-- END submission_monitoring

