-- ЛР7. Под postgres в eshop, Auto-Commit. Запускать по блокам; планы каждого варианта — три раза.
-- BEGIN pending
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE status='pending';
-- END pending
-- BEGIN full_index
CREATE INDEX idx_orders_status ON orders(status);
SELECT pg_relation_size('idx_orders_status') AS bytes,pg_size_pretty(pg_relation_size('idx_orders_status')) AS size_full;
-- END full_index
-- BEGIN partial_index
DROP INDEX idx_orders_status;
CREATE INDEX idx_orders_active ON orders(status) WHERE status IN ('pending','processing');
SELECT pg_relation_size('idx_orders_active') AS bytes,pg_size_pretty(pg_relation_size('idx_orders_active')) AS size_partial;
-- END partial_index
-- BEGIN delivered
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE status='delivered';
-- END delivered
-- BEGIN recent_pending
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE status='pending' AND created_at>=now()-INTERVAL '30 days';
-- END recent_pending
-- BEGIN composite_index
CREATE INDEX idx_orders_status_created ON orders(status,created_at);
-- END composite_index
-- BEGIN product_orders
EXPLAIN (ANALYZE, BUFFERS) SELECT count(*),sum(quantity) FROM order_items WHERE product_id=42;
-- END product_orders
-- BEGIN concurrent_index
-- Выполнять отдельно, не внутри BEGIN/COMMIT.
CREATE INDEX CONCURRENTLY idx_order_items_product ON order_items(product_id);
-- END concurrent_index
-- BEGIN index_validity
SELECT c.relname AS index_name,i.indisvalid,i.indisready FROM pg_index i
JOIN pg_class c ON c.oid=i.indexrelid WHERE i.indrelid='order_items'::regclass ORDER BY 1;
-- END index_validity
-- BEGIN email_lower
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM customers WHERE LOWER(email)=LOWER('C42@Example.com');
-- END email_lower
-- BEGIN email_index
CREATE INDEX idx_customers_email_lower ON customers(LOWER(email));
ANALYZE customers;
-- END email_index
-- BEGIN email_exact
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM customers WHERE email='C42@Example.com';
-- END email_exact
-- BEGIN unused
SELECT stats_reset FROM pg_stat_database WHERE datname=current_database();
SELECT s.relname AS table_name,s.indexrelname AS index_name,
 pg_size_pretty(pg_relation_size(s.indexrelid)) AS index_size,s.idx_scan
FROM pg_stat_user_indexes s JOIN pg_index i ON i.indexrelid=s.indexrelid
WHERE s.idx_scan=0 AND NOT i.indisunique
 AND NOT EXISTS(SELECT 1 FROM pg_constraint c WHERE c.conindid=s.indexrelid)
ORDER BY pg_relation_size(s.indexrelid) DESC;
-- END unused
-- BEGIN name_lower
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM products WHERE LOWER(name)='товар 42';
-- END name_lower
-- BEGIN name_index
CREATE INDEX idx_products_name_lower ON products(LOWER(name));
-- END name_index
-- BEGIN name_forced
SET enable_seqscan=off;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM products WHERE LOWER(name)='товар 42';
RESET enable_seqscan;
SHOW enable_seqscan;
-- END name_forced
-- BEGIN sizes
SELECT tablename,indexname,pg_relation_size(format('%I.%I',schemaname,indexname)::regclass) AS bytes,
 pg_size_pretty(pg_relation_size(format('%I.%I',schemaname,indexname)::regclass)) AS size,indexdef
FROM pg_indexes WHERE schemaname='public' ORDER BY tablename,indexname;
-- END sizes
-- BEGIN name_locale_control
-- В eshop локаль C: отдельно проверить преобразование кириллицы и положительный поиск.
SELECT datcollate,datctype FROM pg_database WHERE datname=current_database();
SELECT id,name,LOWER(name) AS lowered,LOWER('Товар 42') AS input_lowered FROM products WHERE id=42;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM products WHERE LOWER(name)=LOWER('Товар 42');
-- END name_locale_control
