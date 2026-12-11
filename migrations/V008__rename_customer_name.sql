-- V008: учебный expand/contract в одной транзакции. Для production — несколько релизов.
-- Проверено: name и customer_name представления имеют тип TEXT; DEFAULT,
-- отдельного ACL, комментария и индекса у исходного name нет.
ALTER TABLE customers ADD COLUMN full_name TEXT;
UPDATE customers SET full_name=name;
DO $$ BEGIN
 IF (SELECT count(*) FROM customers)<>20000
 OR EXISTS(SELECT 1 FROM customers WHERE full_name IS NULL OR full_name IS DISTINCT FROM name) THEN
  RAISE EXCEPTION 'Проверка переноса имён не пройдена: V008 остановлена';
 END IF;
END $$;
ALTER TABLE customers ALTER COLUMN full_name SET NOT NULL;

-- CREATE OR REPLACE сохраняет существующие OID, владельца, ACL и комментарий.
CREATE OR REPLACE VIEW orders_summary WITH (security_invoker=true) AS
SELECT c.full_name AS customer_name,c.region,o.status,
       count(*) AS order_count,sum(o.total_amount) AS total_revenue
FROM customers c JOIN orders o ON o.customer_id=c.id
GROUP BY c.full_name,c.region,o.status;

DO $$ BEGIN
 IF EXISTS(
  SELECT 1 FROM pg_depend d JOIN pg_attribute a ON a.attrelid=d.refobjid AND a.attnum=d.refobjsubid
  WHERE d.refclassid='pg_class'::regclass AND a.attrelid='public.customers'::regclass
  AND a.attname='name' AND NOT a.attisdropped
 ) THEN RAISE EXCEPTION 'Остались зависимости name: удаление остановлено'; END IF;
END $$;
ALTER TABLE customers DROP COLUMN name;
