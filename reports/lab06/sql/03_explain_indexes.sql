-- ЛР6. EXPLAIN до/после — по три запуска, сравнивать третий.
-- BEGIN indexes_before
SELECT tablename,indexname,indexdef FROM pg_indexes WHERE schemaname='public' ORDER BY indexname;
SELECT c.conrelid::regclass AS tbl,a.attname AS fk_column,pg_get_constraintdef(c.oid)
FROM pg_constraint c JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=c.conkey[1]
WHERE c.contype='f' AND c.connamespace='public'::regnamespace
 AND NOT EXISTS(SELECT 1 FROM pg_index i WHERE i.indrelid=c.conrelid
 AND i.indkey[0]=c.conkey[1] AND i.indisvalid AND i.indpred IS NULL) ORDER BY 1,2;
-- END indexes_before

-- BEGIN update_rollback
SELECT count(*) AS cancelled_before FROM orders WHERE status='cancelled';
BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
UPDATE orders SET status='cancelled' WHERE created_at<now()-interval '700 days';
ROLLBACK;
SELECT count(*) AS cancelled_after_rollback FROM orders WHERE status='cancelled';
-- END update_rollback

-- BEGIN delete_rollback
-- Фактический FK имеет ON DELETE CASCADE: удалить заказ и вернуть его с позициями откатом.
BEGIN;
EXPLAIN (ANALYZE, BUFFERS) DELETE FROM orders WHERE id=1;
ROLLBACK;
-- END delete_rollback

-- BEGIN delete_teacher
-- Буквальный пример преподавателя: позиции удаляются до DELETE заказа, всё откатывается.
BEGIN;
DELETE FROM order_items WHERE order_id=1;
EXPLAIN (ANALYZE, BUFFERS) DELETE FROM orders WHERE id=1;
ROLLBACK;
-- END delete_teacher

-- BEGIN status_index
CREATE INDEX idx_lab6_orders_status ON orders(status);
-- END status_index

-- BEGIN status_cleanup
DROP INDEX idx_lab6_orders_status;
-- END status_cleanup

-- BEGIN mandatory_indexes
CREATE INDEX IF NOT EXISTS idx_customers_region ON customers(region);
CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at);
CREATE INDEX IF NOT EXISTS idx_orders_customer_id ON orders(customer_id);
CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items(order_id);
-- END mandatory_indexes

-- BEGIN auto_explain
-- Только этот отдельный сеанс; после закрытия LOAD/SET не действуют на другие соединения.
LOAD 'auto_explain';
SET auto_explain.log_min_duration=0;
SET auto_explain.log_analyze=on;
SET auto_explain.log_buffers=on;
SET client_min_messages=log;
SELECT count(*) FROM order_items;
-- END auto_explain
-- BEGIN basic
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.name, COUNT(o.id)
FROM   customers c
LEFT   JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name;
-- END basic

-- BEGIN join
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.id, o.status, c.email, c.region,
       SUM(oi.unit_price * oi.quantity) AS total
FROM   orders o
JOIN   customers c ON c.id = o.customer_id
JOIN   order_items oi ON oi.order_id = o.id
WHERE  c.region = 'MSK'
  AND  o.created_at > now() - interval '30 days'
GROUP  BY o.id, o.status, c.email, c.region
ORDER  BY total DESC;
-- END join

-- BEGIN hash_small
SET work_mem='64kB';
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.id, o.status, c.email, c.region,
       SUM(oi.unit_price * oi.quantity) AS total
FROM   orders o
JOIN   customers c ON c.id = o.customer_id
JOIN   order_items oi ON oi.order_id = o.id
WHERE  c.region = 'MSK'
  AND  o.created_at > now() - interval '30 days'
GROUP  BY o.id, o.status, c.email, c.region
ORDER  BY total DESC;
RESET work_mem;
-- END hash_small

-- BEGIN explain_q1
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM   customers c
LEFT   JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name
ORDER  BY revenue DESC NULLS LAST;
-- END explain_q1

-- BEGIN explain_q2
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE status = 'pending' ORDER BY created_at;
-- END explain_q2

-- BEGIN explain_q3
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.name, SUM(oi.quantity) AS total_sold
FROM   products p
JOIN   order_items oi ON oi.product_id = p.id
GROUP  BY p.id, p.name
ORDER  BY total_sold DESC;
-- END explain_q3


-- BEGIN hash_small_q1
-- Контроль большего Hash Join: исходный запрос 2.3 на 64kB может избежать spill перестановкой JOIN.
SET work_mem='64kB';
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM   customers c
LEFT   JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name
ORDER  BY revenue DESC NULLS LAST;
RESET work_mem;
-- END hash_small_q1

-- BEGIN hash_spill_control
-- Дополнительный контроль того же запроса: лимит хеша 64kB вместо 128kB (множитель 1 вместо 2).
-- Обычный опыт hash_small остаётся отдельным результатом; глобальные параметры не меняются.
SET work_mem='64kB';
SET hash_mem_multiplier=1;
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.id, o.status, c.email, c.region,
       SUM(oi.unit_price * oi.quantity) AS total
FROM   orders o
JOIN   customers c ON c.id = o.customer_id
JOIN   order_items oi ON oi.order_id = o.id
WHERE  c.region = 'MSK'
  AND  o.created_at > now() - interval '30 days'
GROUP  BY o.id, o.status, c.email, c.region
ORDER  BY total DESC;
RESET hash_mem_multiplier;
RESET work_mem;
-- END hash_spill_control
-- BEGIN comparison_begin
-- Один сеанс и одна транзакция фиксируют now(): одинаковая граница дат до и после индексов.
BEGIN;
SET LOCAL lock_timeout='5s';
-- END comparison_begin

-- BEGIN comparison_end
COMMIT;
-- END comparison_end
