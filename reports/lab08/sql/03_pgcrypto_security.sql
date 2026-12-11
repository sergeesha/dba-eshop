-- ЛР8. pgcrypto. Под postgres, только после страховки и проверки TLS.
-- Блоки с $1 выполняются PQexecParams: секрет передаётся отдельно от текста SQL.
-- Не подставлять ключ через psql, SQL-литерал, переменную GUC или командную строку.
-- BEGIN initial_phone_state
SELECT count(*) AS customers,count(phone) AS filled_phone,
 count(*) FILTER(WHERE phone IS NULL) AS null_phone FROM customers;
SELECT column_name,data_type FROM information_schema.columns
WHERE table_schema='public' AND table_name='customers' ORDER BY ordinal_position;
-- END initial_phone_state

-- BEGIN install_crypto
CREATE EXTENSION IF NOT EXISTS pgcrypto;
SELECT extname,extversion FROM pg_extension WHERE extname='pgcrypto';
-- END install_crypto

-- BEGIN secret_transaction
BEGIN;
SET LOCAL log_parameter_max_length=0;
SET LOCAL log_parameter_max_length_on_error=0;
-- Отключается только вывод значений параметров в этой транзакции, аудит не отключается.
SET LOCAL pgaudit.log_parameter=off;
SELECT current_setting('log_statement') AS log_statement,
 current_setting('log_parameter_max_length') AS parameter_log_limit,
 current_setting('log_parameter_max_length_on_error') AS error_parameter_log_limit,
 current_setting('pgaudit.log_parameter') AS audit_parameters,
 current_setting('pgaudit.log') AS audit_classes;
ALTER TABLE customers ADD COLUMN IF NOT EXISTS phone_encrypted BYTEA;
-- END secret_transaction

-- BEGIN phone_guard
-- При masked_without_cipher > 0 немедленно ROLLBACK; маску шифровать нельзя.
SELECT count(*) FILTER(WHERE phone='***' AND phone_encrypted IS NULL) AS masked_without_cipher,
 count(*) FILTER(WHERE phone_encrypted IS NOT NULL) AS existing_cipher FROM customers;
-- END phone_guard

-- BEGIN fill_phones
UPDATE customers SET phone='+7-900-' || lpad((id % 10000000)::text,7,'0') WHERE phone IS NULL;
-- END fill_phones

-- BEGIN encrypt
UPDATE customers SET phone_encrypted=pgp_sym_encrypt(phone,$1::text,'cipher-algo=aes256')
WHERE phone IS NOT NULL AND phone<>'***' AND phone_encrypted IS NULL;
-- END encrypt

-- BEGIN verify_before_mask
-- Драйвер проверяет encrypted=total и exact_matches=unmasked; иначе ROLLBACK.
SELECT count(*) AS total,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone<>'***') AS unmasked,
 count(*) FILTER(WHERE phone<>'***' AND pgp_sym_decrypt(phone_encrypted,$1::text)=phone) AS exact_matches
FROM customers;
-- END verify_before_mask

-- BEGIN mask
UPDATE customers SET phone='***' WHERE phone_encrypted IS NOT NULL AND phone IS DISTINCT FROM '***';
-- END mask

-- BEGIN verify_decryption
-- Для исходного набора все телефоны NULL, поэтому заполнены точной учебной формулой.
-- Если в исходных данных были иные корректные телефоны, сравнение с формулой не универсально.
SELECT count(*) AS total,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked,
 count(*) FILTER(WHERE phone IS NOT NULL AND phone<>'***') AS open_phones,
 count(*) FILTER(WHERE pgp_sym_decrypt(phone_encrypted,$1::text)=
 '+7-900-' || lpad((id % 10000000)::text,7,'0')) AS decrypted_formula_matches FROM customers;
-- END verify_decryption
-- BEGIN commit_secret
COMMIT;
-- END commit_secret
-- BEGIN rollback_secret
ROLLBACK;
-- END rollback_secret

-- BEGIN masked_state
SELECT count(*) AS total,count(phone_encrypted) AS encrypted,
 count(*) FILTER(WHERE phone='***') AS masked,
 count(*) FILTER(WHERE phone IS NULL OR phone<>'***') AS unmasked,
 min(octet_length(phone_encrypted)) AS min_cipher_bytes,
 max(octet_length(phone_encrypted)) AS max_cipher_bytes FROM customers;
SELECT name,setting FROM pg_settings WHERE name IN
 ('log_parameter_max_length','log_parameter_max_length_on_error','log_min_duration_statement','work_mem','enable_seqscan');
-- END masked_state

-- BEGIN analyst_without_context
-- Новое прямое соединение analyst_ivanova; контекст региона ещё не установлен.
SELECT session_user,current_user,current_setting('app.current_region',true) AS region_context,
 count(*) AS visible_customers FROM customers;
-- END analyst_without_context
-- BEGIN analyst_with_context
BEGIN;
SET LOCAL app.current_region='MSK';
SELECT session_user,current_user,pg_backend_pid(),count(*) AS visible_customers,
 count(*) FILTER(WHERE region='MSK') AS msk_only,
 count(*) FILTER(WHERE phone='***') AS masked,
 count(phone_encrypted) AS encrypted FROM customers;
SELECT id,region,phone,pg_typeof(phone_encrypted) AS encrypted_type,
 octet_length(phone_encrypted) AS encrypted_bytes,
 left(encode(phone_encrypted,'hex'),24) AS ciphertext_prefix FROM customers ORDER BY id LIMIT 2;
COMMIT;
-- END analyst_with_context

-- BEGIN final_counts
SELECT 'customers' AS table_name,count(*) AS rows FROM customers
UNION ALL SELECT 'products',count(*) FROM products
UNION ALL SELECT 'orders',count(*) FROM orders
UNION ALL SELECT 'order_items',count(*) FROM order_items
UNION ALL SELECT 'audit_log',count(*) FROM audit_log
UNION ALL SELECT 'price_history',count(*) FROM price_history ORDER BY table_name;
SELECT status,count(*) FROM orders GROUP BY status ORDER BY status;
SELECT count(*) AS indexes,count(*) FILTER(WHERE NOT indisvalid OR NOT indisready) AS invalid
FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace;
SELECT count(*) AS constraints,count(*) FILTER(WHERE NOT convalidated) AS unvalidated
FROM pg_constraint WHERE connamespace='public'::regnamespace;
SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname;
SELECT relname,relrowsecurity,reloptions FROM pg_class WHERE oid IN ('orders'::regclass,'customers'::regclass);
-- END final_counts
-- BEGIN secret_leak_check
-- Только внутри защищённой транзакции с log_parameter_max_length=0.
-- Ключ передаётся параметром, его значение не становится частью SQL-текста.
SELECT count(*) AS statements_containing_key FROM pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database()) AND strpos(query,$1::text)>0;
-- END secret_leak_check
-- BEGIN analyst_key_access
-- Отдельное соединение analyst_ivanova; ожидается 42501, данные файла не выводятся.
SELECT octet_length(pg_read_binary_file('C:/DBA_private/lab8/keys/phone_key.dpapi')) AS key_file_bytes;
-- END analyst_key_access

-- BEGIN screen_encryption
SELECT current_database(),current_user,count(*) AS customers,
 count(phone_encrypted) AS encrypted,count(*) FILTER(WHERE phone='***') AS masked,
 count(*) FILTER(WHERE phone IS NULL OR phone<>'***') AS unmasked,
 min(octet_length(phone_encrypted)) AS min_cipher_bytes,
 max(octet_length(phone_encrypted)) AS max_cipher_bytes FROM customers;
-- END screen_encryption

-- BEGIN screen_final
WITH counts AS (
 SELECT 'customers' AS table_name,count(*) AS rows FROM customers
 UNION ALL SELECT 'products',count(*) FROM products
 UNION ALL SELECT 'orders',count(*) FROM orders
 UNION ALL SELECT 'order_items',count(*) FROM order_items
 UNION ALL SELECT 'audit_log',count(*) FROM audit_log
 UNION ALL SELECT 'price_history',count(*) FROM price_history
) SELECT current_user,table_name,rows FROM counts ORDER BY table_name;
-- END screen_final
-- BEGIN review_decryption
-- Только проверка существующего ciphertext; параметр $1 передаётся отдельно через libpq.
SELECT count(*)=20000 AND count(phone_encrypted)=20000
 AND count(*) FILTER(WHERE phone='***')=20000
 AND count(*) FILTER(WHERE pgp_sym_decrypt(phone_encrypted,$1::text)=
  '+7-900-' || lpad((id % 10000000)::text,7,'0'))=20000 AS verified
FROM customers;
-- END review_decryption
-- BEGIN review_readonly_guard
BEGIN READ ONLY;
SET LOCAL log_parameter_max_length=0;
SET LOCAL log_parameter_max_length_on_error=0;
SET LOCAL pgaudit.log_parameter=off;
-- END review_readonly_guard