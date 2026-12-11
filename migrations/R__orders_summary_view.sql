-- R: сводка заказов. security_invoker сохраняет проверку прав и RLS вызывающей роли.
CREATE OR REPLACE VIEW orders_summary WITH (security_invoker = true) AS
SELECT c.full_name AS customer_name,
       c.region,
       o.status,
       COUNT(*) AS order_count,
       SUM(o.total_amount) AS total_revenue
FROM customers c
JOIN orders o ON o.customer_id = c.id
GROUP BY c.full_name, c.region, o.status;

COMMENT ON VIEW orders_summary IS 'Сводка заказов по покупателю, региону и статусу';
