-- LAB 02 / 00_inventory.sql

SELECT current_database() AS database_name,
       current_user AS current_user,
       version() AS server_version;

-- Таблицы и колонки
SELECT table_name, ordinal_position, column_name, data_type,
       is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public'
ORDER BY table_name, ordinal_position;

-- Количество строк в имеющихся таблицах (только таблицы задания и известные дополнительные)
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM public.customers
UNION ALL SELECT 'products', COUNT(*) FROM public.products
UNION ALL SELECT 'orders', COUNT(*) FROM public.orders
UNION ALL SELECT 'order_items', COUNT(*) FROM public.order_items
UNION ALL SELECT 'audit_log', COUNT(*) FROM public.audit_log
UNION ALL SELECT 'price_history', COUNT(*) FROM public.price_history
ORDER BY table_name;

-- Покупатели и число связанных заказов.
SELECT c.id, c.name, c.email, c.region, COUNT(o.id) AS orders_count
FROM public.customers c
LEFT JOIN public.orders o ON o.customer_id = c.id
GROUP BY c.id, c.name, c.email, c.region
ORDER BY c.id;

-- Заказы
SELECT id, customer_id, status, total_amount, created_at
FROM public.orders
ORDER BY id;

-- Проверка внешних ключей
SELECT tc.table_name, kcu.column_name,
       ccu.table_name AS referenced_table,
       ccu.column_name AS referenced_column,
       tc.constraint_name
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name
 AND tc.constraint_schema = kcu.constraint_schema
JOIN information_schema.constraint_column_usage ccu
  ON ccu.constraint_name = tc.constraint_name
 AND ccu.constraint_schema = tc.constraint_schema
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND tc.constraint_schema = 'public'
ORDER BY tc.table_name, kcu.column_name;

-- Роли, атрибуты и членство
SELECT rolname, rolcanlogin, rolsuper, rolcreaterole, rolcreatedb, rolbypassrls
FROM pg_roles
WHERE rolname IN (
 'eshop_readonly','eshop_app','analyst_ivanova','app_backend',
 'eshop_report','analyst_petrov','eshop_manager'
)
ORDER BY rolname;

SELECT member_role.rolname AS member,
       granted_role.rolname AS granted_role
FROM pg_auth_members m
JOIN pg_roles granted_role ON granted_role.oid = m.roleid
JOIN pg_roles member_role ON member_role.oid = m.member
WHERE granted_role.rolname IN (
 'eshop_readonly','eshop_app','eshop_report','eshop_manager'
)
ORDER BY member, granted_role;

-- RLS и политики
SELECT c.relname AS table_name, c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS force_rls
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relname IN ('customers','orders');

SELECT schemaname, tablename, policyname, permissive,
       roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('customers','orders')
ORDER BY tablename, policyname;

-- Привилегии ролей на основных таблицах
SELECT
  has_table_privilege('analyst_ivanova','public.customers','SELECT') AS analyst_select_customers,
  has_table_privilege('analyst_ivanova','public.customers','INSERT') AS analyst_insert_customers,
  has_table_privilege('app_backend','public.orders','SELECT') AS app_select_orders,
  has_table_privilege('eshop_manager','public.customers','SELECT') AS manager_select_customers,
  has_table_privilege('eshop_manager','public.customers','INSERT') AS manager_insert_customers,
  has_table_privilege('eshop_manager','public.customers','UPDATE') AS manager_update_customers;

-- Полный DDL-контроль, владелец, точность NUMERIC и действия FK.
SELECT datname,pg_get_userbyid(datdba) AS owner FROM pg_database WHERE datname=current_database();
SELECT nspname,pg_get_userbyid(nspowner) AS owner FROM pg_namespace WHERE nspname='public';
SELECT c.relname,pg_get_userbyid(c.relowner) AS owner,c.relkind,c.relacl
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','S') ORDER BY c.relname;
SELECT c.relname,a.attname,format_type(a.atttypid,a.atttypmod) AS type,
       a.attnotnull,pg_get_expr(d.adbin,d.adrelid) AS default_value
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped
LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname,a.attnum;
SELECT conrelid::regclass AS table_name,conname,pg_get_constraintdef(oid) AS definition
FROM pg_constraint WHERE connamespace='public'::regnamespace ORDER BY conrelid::regclass::text,conname;
SELECT * FROM public.customers ORDER BY id;
SELECT * FROM public.products ORDER BY id;
SELECT * FROM public.order_items ORDER BY id;
SELECT o.id,o.total_amount,sum(i.quantity*i.unit_price) AS calculated,
       o.total_amount=sum(i.quantity*i.unit_price) AS matches
FROM public.orders o JOIN public.order_items i ON i.order_id=o.id GROUP BY o.id ORDER BY o.id;

-- Пункт 2.4 оригинала: прямые GRANT, унаследованные права отдельно ниже.
SELECT grantee,privilege_type,is_grantable
FROM information_schema.table_privileges WHERE table_name='orders' ORDER BY grantee;
SELECT r.rolname,has_database_privilege(r.rolname,current_database(),'CONNECT') AS connect,
       has_schema_privilege(r.rolname,'public','USAGE') AS usage
FROM pg_roles r WHERE r.rolname IN ('eshop_readonly','eshop_app','eshop_report','eshop_manager',
'analyst_ivanova','app_backend','analyst_petrov') ORDER BY r.rolname;
SELECT r.role_name,t.table_name,
 has_table_privilege(r.role_name,'public.'||t.table_name,'SELECT') AS sel,
 has_table_privilege(r.role_name,'public.'||t.table_name,'INSERT') AS ins,
 has_table_privilege(r.role_name,'public.'||t.table_name,'UPDATE') AS upd,
 has_table_privilege(r.role_name,'public.'||t.table_name,'DELETE') AS del
FROM (VALUES ('eshop_readonly'),('eshop_app'),('eshop_report'),('eshop_manager')) r(role_name)
CROSS JOIN (VALUES ('customers'),('products'),('orders'),('order_items'),('audit_log'),('price_history')) t(table_name)
ORDER BY r.role_name,t.table_name;
SELECT r.role_name,c.relname,has_sequence_privilege(r.role_name,c.oid,'USAGE') AS usage,
 has_sequence_privilege(r.role_name,c.oid,'SELECT') AS sel
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN (VALUES ('eshop_app'),('eshop_manager')) r(role_name)
WHERE n.nspname='public' AND c.relkind='S' ORDER BY r.role_name,c.relname;
SELECT defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl FROM pg_default_acl;
-- Необязательный пользователь существующей локальной конфигурации.
SELECT rolname,rolcanlogin,rolsuper,rolcreaterole,rolcreatedb,rolbypassrls
FROM pg_roles WHERE rolname='manager_smirnov';
SELECT pid,usename,state FROM pg_stat_activity
WHERE datname=current_database() AND state LIKE 'idle in transaction%';

-- Финальная сводка после всех транзакционных тестов.
SELECT current_database(), current_user,
 (SELECT count(*) FROM pg_tables WHERE schemaname='public') AS tables,
 (SELECT count(*) FROM public.customers) AS customers,
 (SELECT count(*) FROM public.products) AS products,
 (SELECT count(*) FROM public.orders) AS orders,
 (SELECT count(*) FROM public.order_items) AS items,
 to_regnamespace('lab02_acl_demo_20261202') IS NULL AS probes_removed;

