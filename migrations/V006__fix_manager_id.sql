-- V006: исправление отозванной V005; 0 означает «менеджер не назначен».
ALTER TABLE orders ADD COLUMN IF NOT EXISTS manager_id INTEGER;
UPDATE orders SET manager_id=0 WHERE manager_id IS NULL;
ALTER TABLE orders ALTER COLUMN manager_id SET NOT NULL;
