-- LAB 02 / 03_roles_privileges.sql
-- Под postgres после 01 и 02. Пароли в файлах не хранятся;
-- существующие LOGIN-роли и их способы подключения сохраняются.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='eshop_readonly') THEN
        CREATE ROLE eshop_readonly NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='eshop_app') THEN
        CREATE ROLE eshop_app NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='analyst_ivanova') THEN
        CREATE ROLE analyst_ivanova LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='app_backend') THEN
        CREATE ROLE app_backend LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='eshop_report') THEN
        CREATE ROLE eshop_report NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='analyst_petrov') THEN
        CREATE ROLE analyst_petrov LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='eshop_manager') THEN
        CREATE ROLE eshop_manager NOLOGIN;
    END IF;
END $$;

DO $$ BEGIN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO eshop_readonly, eshop_app, eshop_report, eshop_manager', current_database());
END $$;
GRANT USAGE ON SCHEMA public TO eshop_readonly, eshop_app, eshop_report, eshop_manager;

-- Аналитик: чтение всех текущих таблиц и будущих таблиц, создаваемых postgres.
GRANT SELECT ON ALL TABLES IN SCHEMA public TO eshop_readonly;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    GRANT SELECT ON TABLES TO eshop_readonly;

-- Backend: чтение справочников, чтение/добавление/изменение заказов и их позиций.
GRANT SELECT ON public.customers, public.products TO eshop_app;
GRANT SELECT, INSERT, UPDATE ON public.orders, public.order_items TO eshop_app;

-- Членство пользователей в групповых ролях.
GRANT eshop_readonly TO analyst_ivanova;
GRANT eshop_app TO app_backend;

-- Часть 4.1: таблица создаётся после default privileges для readonly.
CREATE TABLE IF NOT EXISTS public.audit_log (
    id BIGSERIAL PRIMARY KEY,
    action TEXT,
    created_at TIMESTAMPTZ DEFAULT now()
);

-- Часть 4.2: сначала права на существующие таблицы, затем новая таблица.
-- Повторяемая демонстрация отказа и исправления вынесена в 06 (ROLLBACK).
GRANT SELECT ON ALL TABLES IN SCHEMA public TO eshop_report;
GRANT eshop_report TO analyst_petrov;
CREATE TABLE IF NOT EXISTS public.price_history (
    id BIGSERIAL PRIMARY KEY,
    product_id BIGINT,
    old_price NUMERIC(10,2),
    changed_at TIMESTAMPTZ DEFAULT now()
);
GRANT SELECT ON public.price_history TO eshop_report;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    GRANT SELECT ON TABLES TO eshop_report;
GRANT SELECT ON public.audit_log, public.price_history TO eshop_readonly;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO eshop_app;

-- Менеджер: SELECT, INSERT, UPDATE на все текущие таблицы.
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO eshop_manager;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO eshop_manager;
-- Эти настройки уже были в БД: сохраняем их в воспроизводимом SQL.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE ON TABLES TO eshop_manager;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    GRANT USAGE ON SEQUENCES TO eshop_manager;
COMMIT;

-- Показать членство и права после настройки.
SELECT member_role.rolname AS member, granted_role.rolname AS granted_role
FROM pg_auth_members m
JOIN pg_roles granted_role ON granted_role.oid=m.roleid
JOIN pg_roles member_role ON member_role.oid=m.member
WHERE granted_role.rolname IN ('eshop_readonly','eshop_app','eshop_report')
ORDER BY member, granted_role;

SELECT
 has_table_privilege('analyst_ivanova','public.customers','SELECT') AS analyst_select,
 has_table_privilege('analyst_ivanova','public.customers','INSERT') AS analyst_insert,
 has_table_privilege('app_backend','public.orders','SELECT') AS backend_select_orders,
 has_table_privilege('eshop_manager','public.customers','SELECT') AS manager_select,
 has_table_privilege('eshop_manager','public.customers','INSERT') AS manager_insert,
 has_table_privilege('eshop_manager','public.customers','UPDATE') AS manager_update;
