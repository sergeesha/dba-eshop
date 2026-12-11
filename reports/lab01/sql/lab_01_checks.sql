-- Лабораторная №1. Проверочные запросы для базы Chinook
-- Выполнять в DBeaver, подключившись именно к базе chinook.

-- 1. Версия сервера
SELECT version();

-- 2. Список пользовательских таблиц схемы public
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_type = 'BASE TABLE'
ORDER BY table_name;

-- 3. Количество строк в каждой таблице
SELECT 'album' AS table_name, COUNT(*) AS row_count FROM public.album
UNION ALL SELECT 'artist', COUNT(*) FROM public.artist
UNION ALL SELECT 'customer', COUNT(*) FROM public.customer
UNION ALL SELECT 'employee', COUNT(*) FROM public.employee
UNION ALL SELECT 'genre', COUNT(*) FROM public.genre
UNION ALL SELECT 'invoice', COUNT(*) FROM public.invoice
UNION ALL SELECT 'invoice_line', COUNT(*) FROM public.invoice_line
UNION ALL SELECT 'media_type', COUNT(*) FROM public.media_type
UNION ALL SELECT 'playlist', COUNT(*) FROM public.playlist
UNION ALL SELECT 'playlist_track', COUNT(*) FROM public.playlist_track
UNION ALL SELECT 'track', COUNT(*) FROM public.track
ORDER BY table_name;

-- 4. Общее количество строк (сумма по 11 таблицам)
SELECT
    (SELECT COUNT(*) FROM public.album) +
    (SELECT COUNT(*) FROM public.artist) +
    (SELECT COUNT(*) FROM public.customer) +
    (SELECT COUNT(*) FROM public.employee) +
    (SELECT COUNT(*) FROM public.genre) +
    (SELECT COUNT(*) FROM public.invoice) +
    (SELECT COUNT(*) FROM public.invoice_line) +
    (SELECT COUNT(*) FROM public.media_type) +
    (SELECT COUNT(*) FROM public.playlist) +
    (SELECT COUNT(*) FROM public.playlist_track) +
    (SELECT COUNT(*) FROM public.track) AS total_rows;

-- 5. Список внешних ключей
SELECT
    tc.table_name,
    kcu.column_name,
    ccu.table_name AS referenced_table,
    ccu.column_name AS referenced_column,
    tc.constraint_name
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name
 AND tc.constraint_schema = kcu.constraint_schema
JOIN information_schema.constraint_column_usage ccu
  ON ccu.constraint_name = tc.constraint_name
 AND ccu.constraint_schema = tc.constraint_schema
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND tc.constraint_schema = 'public'
ORDER BY tc.table_name, kcu.column_name;
