-- V007: существующим заказам — created_at, новым на этапе расширения — now().
-- В PG17 DEFAULT now() при ADD сразу заполняет старые строки логически,
-- поэтому столбец сначала добавляется БЕЗ DEFAULT. Учебная транзакция целиком
-- удерживает DDL-блокировку; production требует отдельных релизов и батчей.
ALTER TABLE orders ADD COLUMN confirmed_at TIMESTAMPTZ;
ALTER TABLE orders ALTER COLUMN confirmed_at SET DEFAULT now();
UPDATE orders SET confirmed_at=created_at WHERE confirmed_at IS NULL;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM orders WHERE confirmed_at IS NULL) THEN
  RAISE EXCEPTION 'Есть NULL confirmed_at: установка NOT NULL остановлена';
 END IF;
END $$;
ALTER TABLE orders ALTER COLUMN confirmed_at SET NOT NULL;
ALTER TABLE orders ALTER COLUMN confirmed_at DROP DEFAULT;
