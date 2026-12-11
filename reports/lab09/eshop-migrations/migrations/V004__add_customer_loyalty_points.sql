-- V004: баллы покупателей. DEFAULT 0 не запрещает явный NULL.
ALTER TABLE customers
ADD COLUMN loyalty_points INTEGER DEFAULT 0;
