-- ЛР4. Самостоятельная работа. Запускать по блокам под postgres.
-- Только после полного возврата eshop и проверки исходных 3/3/3/4/0/0.

-- BEGIN add_orders
BEGIN;
SET LOCAL lock_timeout='3s';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
 IF (SELECT count(*) FROM public.orders)<>3 OR (SELECT count(*) FROM public.order_items)<>4 THEN
  RAISE EXCEPTION 'Исходные данные отличаются'; END IF;
END $$;
WITH customers AS (SELECT array_agg(id ORDER BY id) AS ids FROM public.customers),
inserted AS (
 INSERT INTO public.orders(customer_id,status,total_amount)
 SELECT ids[1+floor(random()*array_length(ids,1))::int],
        'pending',round((random()*5000)::numeric,2)
 FROM customers CROSS JOIN generate_series(1,100)
 RETURNING id,customer_id,status,total_amount,created_at
)
SELECT count(*) AS added,min(id) AS min_id,max(id) AS max_id,array_agg(id ORDER BY id) AS actual_ids FROM inserted;
COMMIT;
-- END add_orders

-- BEGIN self_state
SELECT current_database() AS database_name,
 (SELECT count(*) FROM public.orders) AS orders,
 (SELECT count(*) FROM public.orders WHERE status='pending') AS pending,
 (SELECT count(*) FROM public.order_items) AS items,
 (SELECT count(*) FROM public.order_items i LEFT JOIN public.orders o ON o.id=i.order_id WHERE o.id IS NULL) AS orphan_items,
 (SELECT count(*)-count(DISTINCT id) FROM public.orders) AS duplicate_ids,
 (SELECT last_value FROM public.orders_id_seq) AS sequence_value;
SELECT md5(coalesce(jsonb_agg(to_jsonb(o) ORDER BY o.id)::text,'[]')) AS orders_fingerprint FROM public.orders o;
SELECT md5(coalesce(jsonb_agg(to_jsonb(i) ORDER BY i.id)::text,'[]')) AS items_fingerprint FROM public.order_items i;
SELECT id,order_id,product_id,quantity,unit_price FROM public.order_items ORDER BY id;
-- END self_state

-- BEGIN delete_pending
-- Разрушительный этап: до него новый custom-дамп должен быть создан и проверен.
BEGIN;
SET LOCAL lock_timeout='3s';
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
 IF (SELECT count(*) FROM public.orders)<>103 OR (SELECT count(*) FROM public.orders WHERE status='pending')<>101
 OR (SELECT count(*) FROM public.order_items)<>4 THEN RAISE EXCEPTION 'Экспериментальный набор изменился'; END IF;
END $$;
WITH removed AS (DELETE FROM public.orders WHERE status='pending' RETURNING id)
SELECT count(*) AS deleted,array_agg(id ORDER BY id) AS deleted_ids FROM removed;
COMMIT;
SELECT clock_timestamp() AS after_delete,id,status,total_amount FROM public.orders ORDER BY id;
SELECT * FROM public.order_items ORDER BY id;
-- END delete_pending

-- BEGIN stage_exists
SELECT datname FROM pg_database WHERE datname='eshop_lab4_stage_20261203';
-- END stage_exists

-- BEGIN stage_marker
COMMENT ON DATABASE eshop_lab4_stage_20261203 IS 'LAB04 Epifanova 2026-12-03 pending staging';
-- END stage_marker

-- BEGIN stage_owner
SELECT shobj_description(oid,'pg_database') FROM pg_database WHERE datname='eshop_lab4_stage_20261203';
-- END stage_owner

-- BEGIN extract_orders
-- Выполняется в собственной staging БД, COPY TO STDOUT — без изменения данных.
COPY (SELECT id,customer_id,status,total_amount,created_at FROM public.orders
WHERE status='pending' ORDER BY id) TO STDOUT;
-- END extract_orders

-- BEGIN extract_items
COPY (SELECT i.id,i.order_id,i.product_id,i.quantity,i.unit_price FROM public.order_items i
JOIN public.orders o ON o.id=i.order_id WHERE o.status='pending' ORDER BY i.id) TO STDOUT;
-- END extract_items

-- BEGIN recover_pending
-- В psql задать pending_data_file — внешний временный SQL с двумя COPY.
-- Он получен из проверенной staging БД, не изменяет постоянную схему.
-- Формат этого файла: COPY lab4_pending_source FROM stdin; затем строки
-- из extract_orders и терминатор \.; COPY lab4_items_source FROM stdin;
-- затем строки из extract_items и терминатор \.. Формирование — в отчёте.
BEGIN;
SET LOCAL lock_timeout='3s';
LOCK TABLE public.orders,public.order_items IN SHARE ROW EXCLUSIVE MODE;
DO $$ BEGIN
 IF current_database()<>'eshop' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Неверное подключение'; END IF;
 IF (SELECT count(*) FROM public.orders)<>2 OR (SELECT count(*) FROM public.order_items)<>3 THEN
  RAISE EXCEPTION 'Неожиданное состояние после удаления'; END IF;
END $$;
CREATE TEMP TABLE lab4_pending_source (
 id bigint PRIMARY KEY,customer_id bigint,status text,total_amount numeric(12,2),created_at timestamptz
) ON COMMIT DROP;
CREATE TEMP TABLE lab4_items_source (
 id bigint PRIMARY KEY,order_id bigint,product_id bigint,quantity integer,unit_price numeric(10,2)
) ON COMMIT DROP;
\i :pending_data_file
DO $$ BEGIN
 IF (SELECT count(*) FROM lab4_pending_source)<>101 OR (SELECT count(*) FROM lab4_items_source)<>1 THEN
  RAISE EXCEPTION 'Неожиданный состав извлечённых данных'; END IF;
 IF EXISTS(SELECT 1 FROM lab4_pending_source WHERE status<>'pending') THEN RAISE EXCEPTION 'Есть не-pending строки'; END IF;
 IF EXISTS(SELECT 1 FROM lab4_pending_source s JOIN public.orders o USING(id))
 OR EXISTS(SELECT 1 FROM lab4_items_source s JOIN public.order_items i USING(id)) THEN
  RAISE EXCEPTION 'Конфликт id: существующие строки не перезаписываются'; END IF;
END $$;
INSERT INTO public.orders(id,customer_id,status,total_amount,created_at)
SELECT id,customer_id,status,total_amount,created_at FROM lab4_pending_source ORDER BY id;
INSERT INTO public.order_items(id,order_id,product_id,quantity,unit_price)
SELECT id,order_id,product_id,quantity,unit_price FROM lab4_items_source ORDER BY id;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.orders)<>103 OR (SELECT count(*) FROM public.order_items)<>4 THEN
  RAISE EXCEPTION 'Число восстановленных строк не совпало'; END IF;
 IF (SELECT last_value FROM public.orders_id_seq)<(SELECT max(id) FROM public.orders) THEN
  RAISE EXCEPTION 'Последовательность отстаёт от id'; END IF;
END $$;
COMMIT;
-- END recover_pending
