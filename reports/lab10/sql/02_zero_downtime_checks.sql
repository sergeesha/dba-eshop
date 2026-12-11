-- ЛР10. Отдельные блоки; postgres, прямое TLS-подключение. Не выполнять весь файл.

-- BEGIN dependencies
-- До V008: фактические свойства name и зависимые объекты.
SELECT a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,pg_get_expr(d.adbin,d.adrelid) AS default_value,
 col_description(a.attrelid,a.attnum),a.attacl
FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
WHERE a.attrelid='public.customers'::regclass AND a.attname='name' AND NOT a.attisdropped;
SELECT pg_describe_object(d.classid,d.objid,d.objsubid) AS dependent,d.deptype
FROM pg_depend d JOIN pg_attribute a ON a.attrelid=d.refobjid AND a.attnum=d.refobjsubid
WHERE d.refclassid='pg_class'::regclass AND a.attrelid='public.customers'::regclass AND a.attname='name' ORDER BY 1;
SELECT pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid='public.customers'::regclass AND NOT tgisinternal;
SELECT * FROM pg_policies WHERE tablename IN ('customers','orders');
SELECT a.attname,format_type(a.atttypid,a.atttypmod) FROM pg_attribute a WHERE a.attrelid='public.orders_summary'::regclass AND a.attnum>0 AND NOT a.attisdropped ORDER BY a.attnum;
-- END dependencies

-- BEGIN default_demo
-- Только восстановленная eshop_lab10_test ДО V007. Оригинальный DEFAULT now():
-- вся демонстрация откатывается, основная eshop не изменяется.
BEGIN;
DO $$ BEGIN IF current_database()<>'eshop_lab10_test' THEN RAISE EXCEPTION 'Только проверочная БД'; END IF; END $$;
ALTER TABLE orders ADD COLUMN confirmed_at TIMESTAMPTZ DEFAULT now();
SELECT count(*) AS orders,count(*) FILTER(WHERE confirmed_at IS NULL) AS nulls,
 count(*) FILTER(WHERE confirmed_at=created_at) AS equal_created,count(*) FILTER(WHERE confirmed_at=now()) AS equal_default FROM orders;
UPDATE orders SET confirmed_at=created_at WHERE confirmed_at IS NULL;
SELECT attname,atthasmissing FROM pg_attribute WHERE attrelid='orders'::regclass AND attname='confirmed_at' AND NOT attisdropped;
ROLLBACK;
-- END default_demo

-- BEGIN confirmed_after
-- После V007, основная eshop.
SELECT column_name,data_type,is_nullable,column_default FROM information_schema.columns WHERE table_schema='public' AND table_name='orders' AND column_name='confirmed_at';
SELECT count(*) AS orders,count(*) FILTER(WHERE confirmed_at IS NULL) AS nulls,count(*) FILTER(WHERE confirmed_at=created_at) AS equal_created FROM orders;
-- END confirmed_after

-- BEGIN renamed_after
-- После V008 и новой R, основная eshop.
SELECT column_name,data_type,is_nullable FROM information_schema.columns WHERE table_schema='public' AND table_name='customers' AND column_name IN ('name','full_name','loyalty_points','phone_encrypted');
SELECT count(*) AS customers,count(full_name) AS names,count(phone_encrypted) AS encrypted,count(*) FILTER(WHERE phone='***') AS masked,count(*) FILTER(WHERE loyalty_points=0) AS zero_points FROM customers;
SELECT reloptions,relacl,obj_description(oid),pg_get_viewdef(oid,true) FROM pg_class WHERE oid='orders_summary'::regclass;
SELECT count(*) AS groups,sum(order_count) AS orders,sum(total_revenue) AS revenue FROM orders_summary;
WITH expected AS (SELECT c.full_name AS customer_name,c.region,o.status,count(*) AS order_count,sum(o.total_amount) AS total_revenue
FROM customers c JOIN orders o ON o.customer_id=c.id GROUP BY c.full_name,c.region,o.status),
delta AS ((SELECT * FROM expected EXCEPT ALL SELECT * FROM orders_summary) UNION ALL (SELECT * FROM orders_summary EXCEPT ALL SELECT * FROM expected)) SELECT count(*) AS differences FROM delta;
-- END renamed_after

-- BEGIN index_before
-- Перед CONCURRENTLY: нет конфликта имени или эквивалентного индекса.
SELECT indexname,indexdef FROM pg_indexes WHERE schemaname='public' AND tablename='orders' ORDER BY indexname;
SELECT pid,command,phase,blocks_done,blocks_total FROM pg_stat_progress_create_index WHERE datname=current_database();
-- END index_before

-- BEGIN index_create
-- Только один раз, psql Auto-Commit, НЕ ВНУТРИ BEGIN/COMMIT, напрямую eshop:5432.
SET lock_timeout='5s';
SET statement_timeout='120s';
CREATE INDEX CONCURRENTLY idx_orders_total_amount ON public.orders(total_amount DESC);
RESET lock_timeout;
RESET statement_timeout;
-- END index_create

-- BEGIN index_after
SELECT c.relname,i.indisvalid,i.indisready,pg_get_indexdef(c.oid),pg_relation_size(c.oid) AS bytes
FROM pg_class c JOIN pg_index i ON i.indexrelid=c.oid WHERE c.oid='public.idx_orders_total_amount'::regclass;
-- END index_after
