-- V002: добавить категории товаров; SQL актуального задания преподавателя.
CREATE TABLE categories (
    id   SERIAL PRIMARY KEY,
    name TEXT NOT NULL UNIQUE
);

INSERT INTO categories (name) VALUES
    ('Электроника'),
    ('Периферия'),
    ('Аксессуары');

ALTER TABLE products ADD COLUMN category_id INTEGER REFERENCES categories(id);

-- Категория по цене для существующих товаров, без изменения исходных цен.
UPDATE products SET category_id = CASE
    WHEN price >= 5000 THEN 1
    WHEN price >= 1000 THEN 2
    ELSE 3
END
WHERE category_id IS NULL;

COMMENT ON TABLE categories IS 'Категории товаров';
