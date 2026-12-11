-- LAB 02 / 04_rls_policies.sql
-- Под postgres после 03. Настройки меняются одной транзакцией.
BEGIN;

ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

-- Аналитик видит покупателей только выбранного региона.
DROP POLICY IF EXISTS customers_by_region ON public.customers;

CREATE POLICY customers_by_region
ON public.customers
FOR SELECT
TO eshop_readonly
USING (
    region = current_setting('app.current_region', true)
);

-- Менеджер может выполнять разрешённые привилегиями
-- операции над всеми строками customers.
DROP POLICY IF EXISTS customers_manager_all ON public.customers;

CREATE POLICY customers_manager_all
ON public.customers
FOR ALL
TO eshop_manager
USING (true)
WITH CHECK (true);

-- Оригинал ограничивает чтение, а не допустимые статусы INSERT.
DROP POLICY IF EXISTS orders_insert_pending_processing ON public.orders;

CREATE POLICY orders_insert_pending_processing
ON public.orders
FOR INSERT
TO eshop_app
WITH CHECK (true);

-- Приложение может читать только pending и processing.
DROP POLICY IF EXISTS orders_select_pending_processing ON public.orders;

CREATE POLICY orders_select_pending_processing
ON public.orders
FOR SELECT
TO eshop_app
USING (status IN ('pending', 'processing'));

-- UPDATE получает разрешающую политику. При поиске строк дополнительно
-- действует SELECT-политика; её влияние проверяется в 05_tests.sql.
DROP POLICY IF EXISTS orders_update_pending_processing ON public.orders;

CREATE POLICY orders_update_pending_processing
ON public.orders
FOR UPDATE
TO eshop_app
USING (true)
WITH CHECK (true);

-- Менеджеру нужны рабочие операции и на orders, где тоже включён RLS.
-- FOR ALL не выдаёт DELETE: обычной привилегии DELETE у менеджера нет.
DROP POLICY IF EXISTS orders_manager_all ON public.orders;
CREATE POLICY orders_manager_all ON public.orders
TO eshop_manager USING (true) WITH CHECK (true);
COMMIT;

-- Проверка созданных политик.
SELECT
    schemaname,
    tablename,
    policyname,
    roles,
    cmd,
    qual,
    with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('customers', 'orders')
ORDER BY tablename, policyname;
