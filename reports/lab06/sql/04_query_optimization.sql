-- ЛР6. Итоговое задание: Q1 выбран по чистой статистике после четырёх индексов.
-- Исходный Q1 и его EXPLAIN — в 02_pg_stat_statements.sql и 03_explain_indexes.sql.

-- BEGIN optimized
-- Сначала сгруппировать заказы, затем присоединить к клиентам; сохранить клиентов без заказов.
SELECT c.name, COALESCE(s.order_count,0) AS order_count, s.revenue
FROM customers c LEFT JOIN (
 SELECT customer_id, COUNT(*) AS order_count, SUM(total_amount) AS revenue
 FROM orders GROUP BY customer_id
) s ON s.customer_id=c.id
ORDER BY revenue DESC NULLS LAST;
-- END optimized

-- BEGIN optimized_plan
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.name, COALESCE(s.order_count,0) AS order_count, s.revenue
FROM customers c LEFT JOIN (
 SELECT customer_id, COUNT(*) AS order_count, SUM(total_amount) AS revenue
 FROM orders GROUP BY customer_id
) s ON s.customer_id=c.id
ORDER BY revenue DESC NULLS LAST;
-- END optimized_plan

-- BEGIN equivalence
-- EXCEPT ALL в обе стороны проверяет также повторяющиеся строки; порядок равных сумм не задан.
WITH original AS (
 SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
 FROM customers c LEFT JOIN orders o ON o.customer_id=c.id GROUP BY c.id,c.name
), optimized AS (
 SELECT c.name, COALESCE(s.order_count,0) AS order_count,s.revenue
 FROM customers c LEFT JOIN (SELECT customer_id,COUNT(*) AS order_count,SUM(total_amount) AS revenue
 FROM orders GROUP BY customer_id) s ON s.customer_id=c.id
)
SELECT 'original_minus_optimized' AS direction,count(*) AS differences
FROM (SELECT * FROM original EXCEPT ALL SELECT * FROM optimized) d
UNION ALL SELECT 'optimized_minus_original',count(*)
FROM (SELECT * FROM optimized EXCEPT ALL SELECT * FROM original) d;
-- END equivalence

-- BEGIN optimization_stats
SELECT CASE WHEN query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%' THEN 'Q1' ELSE 'Q1 optimized' END AS label,
 calls,round(total_exec_time::numeric,3) AS total_ms,round(mean_exec_time::numeric,3) AS mean_ms,
 round(stddev_exec_time::numeric,3) AS stddev_ms,shared_blks_hit,shared_blks_read,
 round((shared_blks_hit+shared_blks_read)::numeric/NULLIF(calls,0),2) AS pages_per_call
FROM pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user) AND toplevel
 AND (query LIKE 'SELECT c.name, COUNT(o.id) AS order_count%'
 OR query LIKE 'SELECT c.name, COALESCE(s.order_count%') ORDER BY mean_exec_time DESC;
-- END optimization_stats
