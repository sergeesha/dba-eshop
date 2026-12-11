-- ЛР10: выполнять отдельные именованные блоки, postgres, прямой TLS, psql -X -v ON_ERROR_STOP=1.

-- BEGIN restore_acl
-- Только новая eshop_lab10_test после pg_restore; eshop не изменять.
DO $$ BEGIN IF current_database()<>'eshop_lab10_test' THEN RAISE EXCEPTION 'Только проверочная БД'; END IF; END $$;
GRANT SELECT ON public.pg_stat_statements,public.pg_stat_statements_info TO eshop_readonly,eshop_report;
GRANT SELECT,INSERT,UPDATE ON public.pg_stat_statements,public.pg_stat_statements_info TO eshop_manager;
-- END restore_acl

-- BEGIN manager_before
-- Перед V005 и после неудачи, postgres: eshop (или явно указанная проверочная БД).
SELECT current_database();
SELECT column_name,data_type,is_nullable,column_default FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='manager_id';
SELECT installed_rank,version,script,success FROM flyway_schema_history WHERE version IN ('005','006');
SELECT count(*) FROM orders;
-- END manager_before

-- BEGIN manager_after
-- После успешной V006, основная eshop.
SELECT column_name,data_type,is_nullable,column_default FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='manager_id';
SELECT count(*) AS orders,count(*) FILTER(WHERE manager_id=0) AS unassigned,count(*) FILTER(WHERE manager_id IS NULL) AS null_manager FROM orders;
-- END manager_after

-- BEGIN undo_demo
-- Только eshop_lab10_test после пробной V006. Не удалять manager_id в основной eshop.
-- Весь опыт внутри транзакции; её ROLLBACK сохраняет согласованность с историей.
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN IF current_database()<>'eshop_lab10_test' THEN RAISE EXCEPTION 'Только проверочная БД'; END IF; END $$;
SELECT count(*) AS before_column FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='manager_id';
ALTER TABLE public.orders DROP COLUMN IF EXISTS manager_id;
SELECT count(*) AS after_undo_column FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='manager_id';
ROLLBACK;
SELECT count(*) AS after_rollback_column FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='manager_id';
-- END undo_demo
