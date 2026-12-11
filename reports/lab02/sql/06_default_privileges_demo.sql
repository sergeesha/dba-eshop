-- ЛР2. Повторяемая часть 4 без отзыва действующих прав в public.
-- Под postgres; выполнить целиком. Изолированная обычная схема исчезнет
-- после ROLLBACK вместе с таблицами и локальными default privileges.
BEGIN;
CREATE SCHEMA lab02_acl_demo_20261202;
GRANT USAGE ON SCHEMA lab02_acl_demo_20261202 TO eshop_readonly, eshop_report;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA lab02_acl_demo_20261202
    GRANT SELECT ON TABLES TO eshop_readonly;
CREATE TABLE lab02_acl_demo_20261202.audit_log (
    id BIGSERIAL PRIMARY KEY, action TEXT, created_at TIMESTAMPTZ DEFAULT now()
);
SELECT relname, relacl FROM pg_class
WHERE oid = 'lab02_acl_demo_20261202.audit_log'::regclass;
SET LOCAL ROLE analyst_ivanova;
SELECT current_user, count(*) AS audit_rows FROM lab02_acl_demo_20261202.audit_log;
RESET ROLE;

-- Петров получает SELECT лишь на уже существующий audit_log.
GRANT SELECT ON ALL TABLES IN SCHEMA lab02_acl_demo_20261202 TO eshop_report;
SET LOCAL ROLE analyst_petrov;
SELECT current_user, count(*) AS existing_table_rows FROM lab02_acl_demo_20261202.audit_log;
RESET ROLE;
CREATE TABLE lab02_acl_demo_20261202.price_history (
    id BIGSERIAL PRIMARY KEY, product_id BIGINT,
    old_price NUMERIC(10,2), changed_at TIMESTAMPTZ DEFAULT now()
);
SELECT has_table_privilege('analyst_petrov',
    'lab02_acl_demo_20261202.price_history','SELECT') AS before_grant;
SET LOCAL ROLE analyst_petrov;
DO $$ BEGIN
    PERFORM * FROM lab02_acl_demo_20261202.price_history;
    RAISE EXCEPTION 'Проверка провалена: SELECT неожиданно разрешён';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'Ожидаемый отказ SELECT: SQLSTATE %, %', SQLSTATE, SQLERRM;
END $$;
RESET ROLE;
GRANT SELECT ON lab02_acl_demo_20261202.price_history TO eshop_report;
SET LOCAL ROLE analyst_petrov;
SELECT current_user, count(*) AS after_explicit_grant FROM lab02_acl_demo_20261202.price_history;
RESET ROLE;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA lab02_acl_demo_20261202
    GRANT SELECT ON TABLES TO eshop_report;
CREATE TABLE lab02_acl_demo_20261202.future_table (id bigint);
SELECT relname, relacl FROM pg_class
WHERE oid = 'lab02_acl_demo_20261202.future_table'::regclass;
SET LOCAL ROLE analyst_petrov;
SELECT current_user, count(*) AS after_default_grant FROM lab02_acl_demo_20261202.future_table;
RESET ROLE;
ROLLBACK;
SELECT current_user, to_regnamespace('lab02_acl_demo_20261202') IS NULL AS demo_removed;
