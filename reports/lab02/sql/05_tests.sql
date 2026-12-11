-- ЛР2. Реальные ролевые проверки. Под postgres после 03 и 04.
-- Все изменения строк откатываются. Отрицательные тесты действительно
-- выполняют запрещённый запрос и ловят только SQLSTATE 42501.
BEGIN;
SET LOCAL ROLE analyst_ivanova;
SET LOCAL app.current_region = 'MSK';
SELECT current_user, session_user, current_setting('app.current_region') AS region,
       id, name FROM public.customers ORDER BY id;
DO $$ BEGIN
    INSERT INTO public.customers (id,name,email,region)
    VALUES (-20002,'Проверка отказа','lab02-denied@example.invalid','MSK');
    RAISE EXCEPTION 'Проверка провалена: INSERT неожиданно разрешён';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'Ожидаемый отказ INSERT: SQLSTATE %, %', SQLSTATE, SQLERRM;
END $$;
SET LOCAL app.current_region = 'SPB';
SELECT current_user, id, name, region FROM public.customers ORDER BY id;
-- Отсутствие политики orders для аналитика: обычный SELECT разрешён,
-- но RLS не пропускает строки. Дополнительные правила не изобретаются.
SELECT current_user, count(*) AS analyst_orders FROM public.orders;
RESET ROLE;
SELECT current_user, id, name, region FROM public.customers ORDER BY id;
ROLLBACK;

BEGIN;
SET LOCAL ROLE app_backend;
SELECT current_user, id, customer_id, status, total_amount FROM public.orders ORDER BY id;
SELECT current_user, count(*) AS backend_customers FROM public.customers;
-- INSERT без RETURNING не нуждается в видимости новой строки по SELECT.
INSERT INTO public.orders (id,customer_id,status,total_amount)
VALUES (-20002,1,'shipped',0);
SELECT count(*) AS hidden_inserted_order FROM public.orders WHERE id=-20002;
-- Реальный UPDATE видимого заказа, без изменения исходных данных после ROLLBACK.
UPDATE public.orders SET total_amount=total_amount+1 WHERE id=2 RETURNING id,status,total_amount;
UPDATE public.orders SET total_amount=total_amount+1 WHERE id=1;
-- При переходе в скрытый статус PostgreSQL также проверяет SELECT-политику.
DO $$ BEGIN
    UPDATE public.orders SET status='shipped' WHERE id=2;
    RAISE EXCEPTION 'Переход в скрытый статус разрешён';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'Переход в скрытый статус: SQLSTATE %, %', SQLSTATE, SQLERRM;
END $$;
RESET ROLE;
ROLLBACK;

BEGIN;
SET LOCAL ROLE eshop_manager;
SELECT current_user, count(*) AS manager_customers FROM public.customers;
SELECT current_user, count(*) AS manager_orders FROM public.orders;
-- Явные отрицательные id не расходуют последовательности.
INSERT INTO public.customers (id,name,email,region)
VALUES (-20002,'Проверка менеджера','lab02-manager@example.invalid','MSK') RETURNING id,name;
UPDATE public.customers SET phone='test' WHERE id=-20002 RETURNING id,phone;
INSERT INTO public.orders (id,customer_id,status,total_amount)
VALUES (-20002,-20002,'delivered',0) RETURNING id,status;
UPDATE public.orders SET status='shipped' WHERE id=-20002 RETURNING id,status;
-- Проверка остальных таблиц; USAGE последовательностей проверяется в 00.
-- Последовательности намеренно не расходуются: nextval не откатывается.
INSERT INTO public.products (id,name,price) VALUES (-20002,'Проверка',1);
UPDATE public.products SET price=2 WHERE id=-20002;
INSERT INTO public.order_items (id,order_id,product_id,quantity,unit_price)
VALUES (-20002,-20002,-20002,1,2);
UPDATE public.order_items SET quantity=2 WHERE id=-20002;
INSERT INTO public.audit_log (id,action) VALUES (-20002,'Проверка');
UPDATE public.audit_log SET action='Проверено' WHERE id=-20002;
INSERT INTO public.price_history (id,product_id,old_price) VALUES (-20002,-20002,1);
UPDATE public.price_history SET old_price=2 WHERE id=-20002;
SELECT (SELECT count(*) FROM public.products WHERE id=-20002) AS products,
       (SELECT count(*) FROM public.order_items WHERE id=-20002) AS items,
       (SELECT count(*) FROM public.audit_log WHERE id=-20002) AS audit,
       (SELECT count(*) FROM public.price_history WHERE id=-20002) AS prices;
RESET ROLE;
ROLLBACK;
SELECT current_user, session_user,
       (SELECT count(*) FROM public.customers) AS customers,
       (SELECT count(*) FROM public.orders) AS orders;
