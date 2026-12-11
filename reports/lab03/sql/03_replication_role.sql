-- ЛР3. Выполнять psql под postgres. Существующую роль с лишними
-- привилегиями автоматически не менять; сначала проверить конфигурацию.
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='repl_user') THEN
  CREATE ROLE repl_user LOGIN REPLICATION NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
 END IF;
 IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='repl_user'
 AND (NOT rolcanlogin OR NOT rolreplication OR rolsuper OR rolcreatedb OR rolcreaterole OR rolbypassrls)) THEN
  RAISE EXCEPTION 'Параметры repl_user требуют отдельного рассмотрения';
 END IF;
END $$;
-- В этой работе случайный пароль сформирован в памяти PowerShell.
-- Его SCRAM-верификатор передан psql через stdin, а не аргументы процесса.
-- Переменная не определена в сдаваемых файлах; без неё пароль не меняется.
\if :{?repl_scram_verifier}
ALTER ROLE repl_user PASSWORD :'repl_scram_verifier';
\endif
SELECT rolname,rolcanlogin,rolreplication,rolsuper,rolcreatedb,rolcreaterole,rolbypassrls
FROM pg_roles WHERE rolname='repl_user';
