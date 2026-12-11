-- LAB 02 / 02_seed_if_empty.sql

DO $$
DECLARE
    n_customers bigint;
    n_products bigint;
    n_orders bigint;
    n_items bigint;
BEGIN
    SELECT COUNT(*) INTO n_customers FROM public.customers;
    SELECT COUNT(*) INTO n_products FROM public.products;
    SELECT COUNT(*) INTO n_orders FROM public.orders;
    SELECT COUNT(*) INTO n_items FROM public.order_items;

    IF n_customers = 0 AND n_products = 0 AND n_orders = 0 AND n_items = 0 THEN
        INSERT INTO public.customers (id, name, email, phone, region) VALUES
          (1, 'Анна Петрова',  'anna@example.com',  '+7-900-111-22-33', 'MSK'),
          (2, 'Игорь Сидоров', 'igor@example.com',  '+7-900-222-33-44', 'SPB'),
          (3, 'Мария Козлова', 'maria@example.com', '+7-900-333-44-55', 'MSK');

        INSERT INTO public.products (id, name, price, stock_qty) VALUES
          (1, 'Ноутбук',    89999.00, 15),
          (2, 'Мышь',        1299.00, 200),
          (3, 'Клавиатура',  3499.00, 100);

        INSERT INTO public.orders (id, customer_id, status, total_amount) VALUES
          (1, 1, 'delivered', 91298.00),
          (2, 2, 'pending',    1299.00),
          (3, 3, 'processing', 3499.00);

        INSERT INTO public.order_items (id, order_id, product_id, quantity, unit_price) VALUES
          (1, 1, 1, 1, 89999.00),
          (2, 1, 2, 1,  1299.00),
          (3, 2, 2, 1,  1299.00),
          (4, 3, 3, 1,  3499.00);

        PERFORM setval(pg_get_serial_sequence('public.customers','id'), 3, true);
        PERFORM setval(pg_get_serial_sequence('public.products','id'), 3, true);
        PERFORM setval(pg_get_serial_sequence('public.orders','id'), 3, true);
        PERFORM setval(pg_get_serial_sequence('public.order_items','id'), 4, true);

        RAISE NOTICE 'Вставлен исходный учебный набор: 3 customers, 3 products, 3 orders, 4 order_items.';
    ELSE
        RAISE NOTICE 'Таблицы не пусты (customers %, products %, orders %, order_items %). Вставка пропущена, существующие данные сохранены.',
            n_customers, n_products, n_orders, n_items;
    END IF;
END $$;

SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM public.customers
UNION ALL SELECT 'products', COUNT(*) FROM public.products
UNION ALL SELECT 'orders', COUNT(*) FROM public.orders
UNION ALL SELECT 'order_items', COUNT(*) FROM public.order_items
ORDER BY table_name;
