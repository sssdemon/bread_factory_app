CREATE TABLE roles (
    role_id SERIAL PRIMARY KEY,
    role_name VARCHAR(30) NOT NULL UNIQUE,
    description VARCHAR(200)
);

CREATE TABLE users (
    user_id SERIAL PRIMARY KEY,
    username VARCHAR(50) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    full_name VARCHAR(100) NOT NULL,
    role_id INTEGER NOT NULL REFERENCES roles(role_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE employee (
    employee_id SERIAL PRIMARY KEY,
    employee_name VARCHAR(100) NOT NULL,
    employee_position VARCHAR(50) NOT NULL,
    department_name VARCHAR(50) NOT NULL,
    salary INTEGER NOT NULL CHECK (salary > 0)
);

CREATE TABLE product (
    product_id SERIAL PRIMARY KEY,
    product_name VARCHAR(50) NOT NULL UNIQUE,
    product_category VARCHAR(30) NOT NULL,
    cost_price INTEGER NOT NULL CHECK (cost_price > 0),
    product_price INTEGER NOT NULL CHECK (product_price > 0),
    raw_material_name VARCHAR(50) NOT NULL,
    CHECK (product_price > cost_price)
);

CREATE TABLE batch (
    batch_number VARCHAR(20) PRIMARY KEY,
    production_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    oven_number VARCHAR(10) NOT NULL,
    shift_number INTEGER NOT NULL CHECK (shift_number IN (1, 2, 3)),
    quality_status VARCHAR(20) NOT NULL
        CHECK (quality_status IN ('Принят', 'Проверен', 'Отправлен', 'Брак')),
    employee_id INTEGER NOT NULL REFERENCES employee(employee_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CHECK (expiry_date > production_date)
);

CREATE TABLE production (
    production_id SERIAL PRIMARY KEY,
    batch_number VARCHAR(20) NOT NULL REFERENCES batch(batch_number)
        ON DELETE CASCADE ON UPDATE CASCADE,
    product_id INTEGER NOT NULL REFERENCES product(product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    raw_material_quantity INTEGER NOT NULL CHECK (raw_material_quantity > 0),
    order_quantity INTEGER NOT NULL CHECK (order_quantity > 0),
    customer_name VARCHAR(100) NOT NULL,
    editor_id INTEGER NOT NULL REFERENCES users(user_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    UNIQUE (batch_number, product_id)
);

CREATE TABLE defect_loss (
    loss_id SERIAL PRIMARY KEY,
    batch_number VARCHAR(20) NOT NULL REFERENCES batch(batch_number)
        ON DELETE CASCADE ON UPDATE CASCADE,
    raw_material_name VARCHAR(50) NOT NULL,
    raw_material_quantity INTEGER NOT NULL CHECK (raw_material_quantity > 0),
    loss_amount INTEGER NOT NULL CHECK (loss_amount > 0),
    reason VARCHAR(200) NOT NULL,
    recorded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE raw_material_supply (
    supply_id SERIAL PRIMARY KEY,
    material_name VARCHAR(50) NOT NULL,
    supplier_name VARCHAR(100) NOT NULL,
    quantity_kg INTEGER NOT NULL CHECK (quantity_kg > 0),
    price_per_kg INTEGER NOT NULL CHECK (price_per_kg > 0),
    supply_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    employee_id INTEGER NOT NULL REFERENCES employee(employee_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CHECK (expiry_date > supply_date)
);

-- Индексы для ускорения JOIN-соединений и фильтрации
CREATE INDEX idx_users_role_id ON users(role_id);
CREATE INDEX idx_batch_employee_id ON batch(employee_id);
CREATE INDEX idx_batch_quality_status ON batch(quality_status);
CREATE INDEX idx_production_batch_number ON production(batch_number);
CREATE INDEX idx_production_product_id ON production(product_id);
CREATE INDEX idx_production_editor_id ON production(editor_id);
CREATE INDEX idx_defect_loss_batch ON defect_loss(batch_number);
CREATE INDEX idx_supply_material ON raw_material_supply(material_name);
CREATE INDEX idx_supply_employee_id ON raw_material_supply(employee_id);


-- ============================================================================
-- 2. ПРЕДСТАВЛЕНИЯ (VIEW) ДЛЯ РАЗНЫХ РОЛЕЙ И СПРАВОЧНИКОВ
-- ============================================================================

-- Полное представление для Администратора
CREATE OR REPLACE VIEW v_production_admin AS
SELECT
    pr.production_id,
    pr.batch_number,
    b.production_date,
    b.expiry_date,
    (b.expiry_date - b.production_date) AS shelf_life_days,
    b.oven_number,
    b.shift_number,
    b.quality_status,
    e.employee_name AS responsible_employee,
    p.product_id,
    p.product_name,
    p.product_category,
    p.cost_price,
    p.product_price,
    p.raw_material_name,
    pr.raw_material_quantity,
    pr.order_quantity,
    (pr.order_quantity * p.cost_price) AS total_cost,
    (pr.order_quantity * p.product_price) AS total_sum,
    (pr.order_quantity * (p.product_price - p.cost_price)) AS profit,
    pr.customer_name,
    u.full_name AS editor_name
FROM production pr
JOIN batch b ON pr.batch_number = b.batch_number
JOIN employee e ON b.employee_id = e.employee_id
JOIN product p ON pr.product_id = p.product_id
JOIN users u ON pr.editor_id = u.user_id;

-- Представление для Финансового менеджера (с ценами, без служебных полей редактора)
CREATE OR REPLACE VIEW v_production_finance AS
SELECT
    pr.production_id,
    pr.batch_number,
    b.production_date,
    b.expiry_date,
    (b.expiry_date - b.production_date) AS shelf_life_days,
    b.oven_number,
    b.shift_number,
    b.quality_status,
    e.employee_name AS responsible_employee,
    p.product_name,
    p.cost_price,
    p.product_price,
    pr.raw_material_quantity,
    pr.order_quantity,
    (pr.order_quantity * p.cost_price) AS total_cost,
    (pr.order_quantity * p.product_price) AS total_sum,
    (pr.order_quantity * (p.product_price - p.cost_price)) AS profit,
    pr.customer_name
FROM production pr
JOIN batch b ON pr.batch_number = b.batch_number
JOIN employee e ON b.employee_id = e.employee_id
JOIN product p ON pr.product_id = p.product_id;

-- Ограниченное представление для Технолога (без цен, прибыли и клиентов)
CREATE OR REPLACE VIEW v_production_tech AS
SELECT
    pr.production_id,
    pr.batch_number,
    b.production_date,
    b.expiry_date,
    (b.expiry_date - b.production_date) AS shelf_life_days,
    b.oven_number,
    b.shift_number,
    b.quality_status,
    e.employee_name AS responsible_employee,
    p.product_id,
    p.product_name,
    p.raw_material_name,
    pr.raw_material_quantity,
    pr.order_quantity
FROM production pr
JOIN batch b ON pr.batch_number = b.batch_number
JOIN employee e ON b.employee_id = e.employee_id
JOIN product p ON pr.product_id = p.product_id;

-- Представления справочников и журналов
CREATE OR REPLACE VIEW v_employees AS
SELECT employee_id, employee_name, employee_position, department_name, salary
FROM employee
ORDER BY employee_id;

CREATE OR REPLACE VIEW v_products AS
SELECT product_id, product_name, product_category, cost_price, product_price, raw_material_name
FROM product
ORDER BY product_id;

CREATE OR REPLACE VIEW v_batches AS
SELECT
    b.batch_number,
    b.production_date,
    b.expiry_date,
    (b.expiry_date - b.production_date) AS shelf_life_days,
    b.oven_number,
    b.shift_number,
    b.quality_status,
    b.employee_id,
    e.employee_name
FROM batch b
JOIN employee e ON b.employee_id = e.employee_id
ORDER BY b.production_date DESC, b.batch_number;

CREATE OR REPLACE VIEW v_defect_losses AS
SELECT
    d.loss_id,
    d.batch_number,
    b.production_date,
    b.oven_number,
    e.employee_name,
    d.raw_material_name,
    d.raw_material_quantity,
    d.loss_amount,
    d.reason
FROM defect_loss d
JOIN batch b ON d.batch_number = b.batch_number
JOIN employee e ON b.employee_id = e.employee_id
ORDER BY d.loss_id DESC;

CREATE OR REPLACE VIEW v_supplies AS
SELECT
    s.supply_id,
    s.material_name,
    s.supplier_name,
    s.quantity_kg,
    s.price_per_kg,
    (s.quantity_kg * s.price_per_kg) AS total_cost,
    s.supply_date,
    s.expiry_date,
    e.employee_name AS accepted_by
FROM raw_material_supply s
JOIN employee e ON s.employee_id = e.employee_id
ORDER BY s.supply_date DESC, s.supply_id DESC;

CREATE OR REPLACE VIEW v_stock_summary AS
WITH materials AS (
    SELECT DISTINCT material_name FROM raw_material_supply
    UNION
    SELECT DISTINCT raw_material_name FROM product
    UNION
    SELECT DISTINCT raw_material_name FROM defect_loss
),
sup AS (
    SELECT material_name, SUM(quantity_kg) AS supplied_kg
    FROM raw_material_supply GROUP BY material_name
),
used AS (
    SELECT p.raw_material_name AS material_name, SUM(pr.raw_material_quantity) AS used_kg
    FROM production pr
    JOIN product p ON pr.product_id = p.product_id
    GROUP BY p.raw_material_name
),
def AS (
    SELECT raw_material_name AS material_name, SUM(raw_material_quantity) AS defect_kg
    FROM defect_loss GROUP BY raw_material_name
)
SELECT
    m.material_name,
    COALESCE(s.supplied_kg, 0) AS supplied_kg,
    COALESCE(u.used_kg, 0) AS used_kg,
    COALESCE(d.defect_kg, 0) AS defect_kg,
    (COALESCE(s.supplied_kg, 0) - COALESCE(u.used_kg, 0) - COALESCE(d.defect_kg, 0)) AS remaining_kg
FROM materials m
LEFT JOIN sup s ON m.material_name = s.material_name
LEFT JOIN used u ON m.material_name = u.material_name
LEFT JOIN def d ON m.material_name = d.material_name
ORDER BY m.material_name;

CREATE OR REPLACE VIEW v_finance_monthly AS
WITH months AS (
    SELECT DISTINCT TO_CHAR(production_date, 'YYYY-MM') AS ym FROM batch
),
prod AS (
    SELECT
        TO_CHAR(b.production_date, 'YYYY-MM') AS ym,
        SUM(pr.order_quantity * p.product_price) AS revenue,
        SUM(pr.order_quantity * p.cost_price) AS cost
    FROM production pr
    JOIN batch b ON pr.batch_number = b.batch_number
    JOIN product p ON pr.product_id = p.product_id
    GROUP BY 1
),
def AS (
    SELECT
        TO_CHAR(b.production_date, 'YYYY-MM') AS ym,
        SUM(d.loss_amount) AS defect_loss
    FROM defect_loss d
    JOIN batch b ON d.batch_number = b.batch_number
    GROUP BY 1
),
pay AS (
    SELECT COALESCE(SUM(salary), 0) AS monthly_payroll FROM employee
)
SELECT
    m.ym AS period_month,
    COALESCE(p.revenue, 0) AS revenue,
    COALESCE(p.cost, 0) AS cost,
    pay.monthly_payroll AS payroll,
    COALESCE(d.defect_loss, 0) AS defect_loss,
    (COALESCE(p.revenue, 0) - COALESCE(p.cost, 0) - pay.monthly_payroll - COALESCE(d.defect_loss, 0)) AS net_profit
FROM months m
CROSS JOIN pay
LEFT JOIN prod p ON m.ym = p.ym
LEFT JOIN def d ON m.ym = d.ym
ORDER BY m.ym DESC;


-- ============================================================================
-- 3. ФУНКЦИИ (СКАЛЯРНЫЕ, ТАБЛИЧНЫЕ И НА ЯЗЫКЕ PLPYTHON3U)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS plpython3u;

-- Скалярная функция: общая стоимость продукции в партии
CREATE OR REPLACE FUNCTION fn_batch_total_value(p_batch_number VARCHAR)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    v_total INTEGER;
BEGIN
    SELECT COALESCE(SUM(pr.order_quantity * p.product_price), 0)
    INTO v_total
    FROM production pr
    JOIN product p ON pr.product_id = p.product_id
    WHERE pr.batch_number = p_batch_number;
    RETURN v_total;
END;
$$;

-- Скалярная функция: общая сумма убытков от брака
CREATE OR REPLACE FUNCTION fn_total_defect_losses()
RETURNS INTEGER LANGUAGE sql AS $$
    SELECT COALESCE(SUM(loss_amount), 0) FROM defect_loss;
$$;

-- Табличная функция: ТОП-N записей выпуска по объёму заказа
CREATE OR REPLACE FUNCTION fn_top_production(p_limit INTEGER DEFAULT 10)
RETURNS TABLE (
    batch_number VARCHAR,
    product_name VARCHAR,
    raw_material_quantity INTEGER,
    order_quantity INTEGER,
    quality_status VARCHAR
)
LANGUAGE sql AS $$
    SELECT
        pr.batch_number,
        p.product_name,
        pr.raw_material_quantity,
        pr.order_quantity,
        b.quality_status
    FROM production pr
    JOIN product p ON pr.product_id = p.product_id
    JOIN batch b ON pr.batch_number = b.batch_number
    ORDER BY pr.order_quantity DESC
    LIMIT p_limit;
$$;

-- Табличные функции для финансовой сводки с фильтрацией по периоду
CREATE OR REPLACE FUNCTION fn_finance_totals_period(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    total_revenue BIGINT,
    total_cost BIGINT,
    total_payroll BIGINT,
    total_defect_loss BIGINT,
    net_profit BIGINT,
    months_count INTEGER
)
LANGUAGE sql AS $$
    WITH m_cnt AS (
        SELECT GREATEST(
            1,
            COUNT(DISTINCT TO_CHAR(production_date, 'YYYY-MM'))::INTEGER
        ) AS cnt
        FROM batch
        WHERE (p_from IS NULL OR production_date >= p_from)
          AND (p_to IS NULL OR production_date <= p_to)
    ),
    prod AS (
        SELECT
            COALESCE(SUM(pr.order_quantity * p.product_price), 0)::BIGINT AS rev,
            COALESCE(SUM(pr.order_quantity * p.cost_price), 0)::BIGINT AS cst
        FROM production pr
        JOIN batch b ON pr.batch_number = b.batch_number
        JOIN product p ON pr.product_id = p.product_id
        WHERE (p_from IS NULL OR b.production_date >= p_from)
          AND (p_to IS NULL OR b.production_date <= p_to)
    ),
    pay AS (
        SELECT (COALESCE(SUM(salary), 0) * (SELECT cnt FROM m_cnt))::BIGINT AS payroll
        FROM employee
    ),
    def AS (
        SELECT COALESCE(SUM(d.loss_amount), 0)::BIGINT AS loss
        FROM defect_loss d
        JOIN batch b ON d.batch_number = b.batch_number
        WHERE (p_from IS NULL OR b.production_date >= p_from)
          AND (p_to IS NULL OR b.production_date <= p_to)
    )
    SELECT
        prod.rev,
        prod.cst,
        pay.payroll,
        def.loss,
        (prod.rev - prod.cst - pay.payroll - def.loss)::BIGINT,
        (SELECT cnt FROM m_cnt)
    FROM prod, pay, def;
$$;

CREATE OR REPLACE FUNCTION fn_finance_by_product_period(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    product_name VARCHAR,
    product_category VARCHAR,
    cost_price INTEGER,
    product_price INTEGER,
    total_qty BIGINT,
    total_cost BIGINT,
    total_revenue BIGINT,
    gross_profit BIGINT
)
LANGUAGE sql AS $$
    SELECT
        p.product_name,
        p.product_category,
        p.cost_price,
        p.product_price,
        COALESCE(SUM(pr.order_quantity), 0)::BIGINT AS total_qty,
        COALESCE(SUM(pr.order_quantity * p.cost_price), 0)::BIGINT AS total_cost,
        COALESCE(SUM(pr.order_quantity * p.product_price), 0)::BIGINT AS total_revenue,
        COALESCE(SUM(pr.order_quantity * (p.product_price - p.cost_price)), 0)::BIGINT AS gross_profit
    FROM product p
    LEFT JOIN (
        SELECT pr.product_id, pr.order_quantity
        FROM production pr
        JOIN batch b ON pr.batch_number = b.batch_number
        WHERE (p_from IS NULL OR b.production_date >= p_from)
          AND (p_to IS NULL OR b.production_date <= p_to)
    ) pr ON p.product_id = pr.product_id
    GROUP BY p.product_id, p.product_name, p.product_category, p.cost_price, p.product_price
    ORDER BY gross_profit DESC;
$$;

CREATE OR REPLACE FUNCTION fn_payroll_period(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    employee_id INTEGER,
    employee_name VARCHAR,
    employee_position VARCHAR,
    department_name VARCHAR,
    monthly_salary INTEGER,
    months_count INTEGER,
    period_salary BIGINT
)
LANGUAGE sql AS $$
    WITH m_cnt AS (
        SELECT GREATEST(
            1,
            COUNT(DISTINCT TO_CHAR(production_date, 'YYYY-MM'))::INTEGER
        ) AS cnt
        FROM batch
        WHERE (p_from IS NULL OR production_date >= p_from)
          AND (p_to IS NULL OR production_date <= p_to)
    )
    SELECT
        e.employee_id,
        e.employee_name,
        e.employee_position,
        e.department_name,
        e.salary AS monthly_salary,
        (SELECT cnt FROM m_cnt) AS months_count,
        (e.salary * (SELECT cnt FROM m_cnt))::BIGINT AS period_salary
    FROM employee e
    ORDER BY e.salary DESC, e.employee_name;
$$;

CREATE OR REPLACE FUNCTION fn_defect_losses_period(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    loss_id INTEGER,
    batch_number VARCHAR,
    production_date DATE,
    oven_number VARCHAR,
    employee_name VARCHAR,
    raw_material_name VARCHAR,
    raw_material_quantity INTEGER,
    loss_amount INTEGER,
    reason VARCHAR
)
LANGUAGE sql AS $$
    SELECT
        d.loss_id,
        d.batch_number,
        b.production_date,
        b.oven_number,
        e.employee_name,
        d.raw_material_name,
        d.raw_material_quantity,
        d.loss_amount,
        d.reason
    FROM defect_loss d
    JOIN batch b ON d.batch_number = b.batch_number
    JOIN employee e ON b.employee_id = e.employee_id
    WHERE (p_from IS NULL OR b.production_date >= p_from)
      AND (p_to IS NULL OR b.production_date <= p_to)
    ORDER BY d.loss_id DESC;
$$;

-- Функция на языке Python внутри PostgreSQL (LANGUAGE plpython3u)
CREATE OR REPLACE FUNCTION fn_py_batch_recommendation(
    p_shelf_life INTEGER,
    p_quality_status VARCHAR
)
RETURNS VARCHAR LANGUAGE plpython3u AS $$
    if p_quality_status == "Брак":
        return "Заблокировано: партия забракована"
    if p_quality_status == "Отправлен":
        return "Партия отгружена клиенту"
    if p_shelf_life <= 2:
        return "Срочная отгрузка (малый срок годности)"
    if p_quality_status == "Принят":
        return "Ожидает финальной проверки технолога"
    return "Готово к отгрузке в полном объёме"
$$;


-- ============================================================================
-- 4. ХРАНИМЫЕ ПРОЦЕДУРЫ CRUD
-- ============================================================================

-- Сотрудники и корректировка оклада
CREATE OR REPLACE PROCEDURE sp_insert_employee(
    p_name VARCHAR, p_position VARCHAR, p_department VARCHAR, p_salary INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO employee (employee_name, employee_position, department_name, salary)
    VALUES (p_name, p_position, p_department, p_salary);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_update_employee(
    p_id INTEGER, p_name VARCHAR, p_position VARCHAR, p_department VARCHAR
)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE employee
    SET employee_name = p_name,
        employee_position = p_position,
        department_name = p_department
    WHERE employee_id = p_id;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_employee(p_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM employee WHERE employee_id = p_id;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_adjust_employee_salary(
    p_emp_id INTEGER, p_percent INTEGER
)
LANGUAGE plpgsql AS $$
DECLARE
    v_new_salary INTEGER;
BEGIN
    IF p_percent = 0 OR p_percent < -50 OR p_percent > 50 THEN
        RAISE EXCEPTION 'Процент изменения должен быть от -50%% до +50%% (и не равен 0)';
    END IF;

    SELECT ROUND(salary * (1 + p_percent / 100.0))::INTEGER
    INTO v_new_salary
    FROM employee WHERE employee_id = p_emp_id;

    IF v_new_salary < 1000 THEN
        RAISE EXCEPTION 'Оклад сотрудника не может быть меньше 1000 ₽';
    END IF;

    UPDATE employee SET salary = v_new_salary WHERE employee_id = p_emp_id;
END;
$$;

-- Продукция
CREATE OR REPLACE PROCEDURE sp_insert_product(
    p_name VARCHAR, p_category VARCHAR, p_cost_price INTEGER,
    p_price INTEGER, p_raw_material VARCHAR
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO product (product_name, product_category, cost_price, product_price, raw_material_name)
    VALUES (p_name, p_category, p_cost_price, p_price, p_raw_material);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_product(p_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM product WHERE product_id = p_id;
END;
$$;

-- Партии
CREATE OR REPLACE PROCEDURE sp_insert_batch(
    p_batch_number VARCHAR, p_prod_date DATE, p_exp_date DATE,
    p_oven VARCHAR, p_shift INTEGER, p_status VARCHAR, p_emp_id INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO batch (batch_number, production_date, expiry_date, oven_number, shift_number, quality_status, employee_id)
    VALUES (p_batch_number, p_prod_date, p_exp_date, p_oven, p_shift, p_status, p_emp_id);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_update_batch_status(
    p_batch_number VARCHAR, p_status VARCHAR
)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE batch SET quality_status = p_status WHERE batch_number = p_batch_number;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_batch(p_batch_number VARCHAR)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM batch WHERE batch_number = p_batch_number;
END;
$$;

-- Выпуск продукции
CREATE OR REPLACE PROCEDURE sp_insert_production(
    p_batch_number VARCHAR, p_product_id INTEGER, p_raw_qty INTEGER,
    p_order_qty INTEGER, p_customer VARCHAR, p_editor_id INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO production (batch_number, product_id, raw_material_quantity, order_quantity, customer_name, editor_id)
    VALUES (p_batch_number, p_product_id, p_raw_qty, p_order_qty, p_customer, p_editor_id);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_production(p_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM production WHERE production_id = p_id;
END;
$$;

-- Убытки по браку (сумма рассчитывается по последней цене сырья со склада)
CREATE OR REPLACE PROCEDURE sp_insert_defect_loss(
    p_batch_number VARCHAR, p_raw_name VARCHAR, p_raw_qty INTEGER, p_reason VARCHAR
)
LANGUAGE plpgsql AS $$
DECLARE
    v_price INTEGER;
BEGIN
    SELECT price_per_kg INTO v_price
    FROM raw_material_supply
    WHERE material_name = p_raw_name
    ORDER BY supply_date DESC, supply_id DESC
    LIMIT 1;

    IF v_price IS NULL THEN
        v_price := 45;
    END IF;

    INSERT INTO defect_loss (batch_number, raw_material_name, raw_material_quantity, loss_amount, reason)
    VALUES (p_batch_number, p_raw_name, p_raw_qty, p_raw_qty * v_price, p_reason);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_defect_loss(p_loss_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM defect_loss WHERE loss_id = p_loss_id;
END;
$$;

-- Поставки сырья
CREATE OR REPLACE PROCEDURE sp_insert_supply(
    p_material VARCHAR, p_supplier VARCHAR, p_qty INTEGER,
    p_price INTEGER, p_supply_date DATE, p_expiry_date DATE, p_employee_id INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO raw_material_supply
        (material_name, supplier_name, quantity_kg, price_per_kg, supply_date, expiry_date, employee_id)
    VALUES (p_material, p_supplier, p_qty, p_price, p_supply_date, p_expiry_date, p_employee_id);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_delete_supply(p_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM raw_material_supply WHERE supply_id = p_id;
END;
$$;


-- ============================================================================
-- 5. ТРИГГЕРЫ (ПО ОДНОМУ НА КАЖДУЮ ИЗ 8 ТАБЛИЦ)
-- ============================================================================

-- 1. Триггер на ROLES
CREATE OR REPLACE FUNCTION trg_fn_protect_roles()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.role_name IN ('admin', 'technologist', 'finance') THEN
        RAISE EXCEPTION 'Нельзя удалить базовую системную роль: %', OLD.role_name;
    END IF;
    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_before_delete_role
BEFORE DELETE ON roles FOR EACH ROW EXECUTE FUNCTION trg_fn_protect_roles();

-- 2. Триггер на USERS
CREATE OR REPLACE FUNCTION trg_fn_normalize_username()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TRIM(NEW.username) = '' THEN
        RAISE EXCEPTION 'Логин пользователя не может быть пустым';
    END IF;
    NEW.username := LOWER(TRIM(NEW.username));
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_user
BEFORE INSERT OR UPDATE ON users FOR EACH ROW EXECUTE FUNCTION trg_fn_normalize_username();

-- 3. Триггер на EMPLOYEE
CREATE OR REPLACE FUNCTION trg_fn_check_employee()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.employee_name IS NULL OR TRIM(NEW.employee_name) = '' THEN
        RAISE EXCEPTION 'ФИО сотрудника не может быть пустым';
    END IF;
    IF NEW.salary IS NULL OR NEW.salary <= 0 THEN
        RAISE EXCEPTION 'Оклад сотрудника должен быть больше нуля';
    END IF;
    NEW.employee_name := TRIM(NEW.employee_name);
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_employee
BEFORE INSERT OR UPDATE ON employee FOR EACH ROW EXECUTE FUNCTION trg_fn_check_employee();

-- 4. Триггер на PRODUCT
CREATE OR REPLACE FUNCTION trg_fn_check_product()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TRIM(NEW.product_name) = '' THEN
        RAISE EXCEPTION 'Название продукции не может быть пустым';
    END IF;
    IF NEW.cost_price <= 0 OR NEW.product_price <= 0 THEN
        RAISE EXCEPTION 'Себестоимость и цена продажи должны быть больше нуля';
    END IF;
    IF NEW.product_price <= NEW.cost_price THEN
        RAISE EXCEPTION 'Цена продажи (% ₽) должна быть выше себестоимости (% ₽)', NEW.product_price, NEW.cost_price;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_product
BEFORE INSERT OR UPDATE ON product FOR EACH ROW EXECUTE FUNCTION trg_fn_check_product();

-- 5. Триггер на BATCH
CREATE OR REPLACE FUNCTION trg_fn_check_batch_dates()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.expiry_date <= NEW.production_date THEN
        RAISE EXCEPTION 'Срок годности (%) должен быть позже даты производства (%)', NEW.expiry_date, NEW.production_date;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_batch
BEFORE INSERT OR UPDATE ON batch FOR EACH ROW EXECUTE FUNCTION trg_fn_check_batch_dates();

-- 6. Триггер на PRODUCTION
CREATE OR REPLACE FUNCTION trg_fn_check_production_batch()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT quality_status INTO v_status FROM batch WHERE batch_number = NEW.batch_number;
    IF v_status = 'Брак' THEN
        RAISE EXCEPTION 'Нельзя оформить выпуск для забракованной партии %', NEW.batch_number;
    END IF;
    IF v_status = 'Отправлен' THEN
        RAISE EXCEPTION 'Нельзя добавлять выпуск в уже отправленную партию %', NEW.batch_number;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_production
BEFORE INSERT OR UPDATE ON production FOR EACH ROW EXECUTE FUNCTION trg_fn_check_production_batch();

-- 7. Триггер на DEFECT_LOSS
CREATE OR REPLACE FUNCTION trg_fn_check_defect_loss()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT quality_status INTO v_status FROM batch WHERE batch_number = NEW.batch_number;
    IF v_status <> 'Брак' THEN
        RAISE EXCEPTION 'Убытки можно фиксировать только для забракованных партий (статус «Брак»).';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_defect_loss
BEFORE INSERT OR UPDATE ON defect_loss FOR EACH ROW EXECUTE FUNCTION trg_fn_check_defect_loss();

-- 8. Триггер на RAW_MATERIAL_SUPPLY
CREATE OR REPLACE FUNCTION trg_fn_check_supply()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TRIM(NEW.supplier_name) = '' THEN
        RAISE EXCEPTION 'Укажите название поставщика сырья';
    END IF;
    IF NEW.expiry_date <= NEW.supply_date THEN
        RAISE EXCEPTION 'Срок годности сырья должен быть позже даты поставки';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_before_save_supply
BEFORE INSERT OR UPDATE ON raw_material_supply FOR EACH ROW EXECUTE FUNCTION trg_fn_check_supply();


-- ============================================================================
-- 6. НАЧАЛЬНОЕ НАПОЛНЕНИЕ ДАННЫМИ И НАСТРОЙКА ЗАЩИЩЁННОЙ РОЛИ БД
-- ============================================================================

INSERT INTO roles (role_name, description) VALUES
('admin', 'Администратор: полный доступ к справочникам, пользователям и аналитике'),
('technologist', 'Технолог: управление партиями, контролем качества, продукцией и складом'),
('finance', 'Финансовый менеджер: финансовая сводка, прибыль, себестоимость и убытки');

INSERT INTO users (username, password_hash, full_name, role_id) VALUES
('admin', 'temp_init_hash', 'Старовойтов Андрей Игоревич', 1),
('tech', 'temp_init_hash', 'Кузнецова Мария Ивановна', 2),
('finance', 'temp_init_hash', 'Соколова Елена Викторовна', 3);

INSERT INTO employee (employee_name, employee_position, department_name, salary) VALUES
('Иванов Иван Иванович', 'Пекарь', 'Цех выпечки', 45000),
('Петрова Анна Сергеевна', 'Старший пекарь', 'Цех выпечки', 55000),
('Сидоров Олег Петрович', 'Кондитер', 'Кондитерский цех', 50000),
('Кузнецова Мария Ивановна', 'Технолог', 'Лаборатория', 60000),
('Морозов Дмитрий Александрович', 'Начальник смены', 'Цех выпечки', 70000),
('Смирнов Алексей Петрович', 'Пекарь', 'Цех выпечки', 45000);

INSERT INTO product (product_name, product_category, cost_price, product_price, raw_material_name) VALUES
('Хлеб Дарницкий', 'Хлеб', 39, 65, 'Мука пшеничная'),
('Батон Нарезной', 'Батон', 33, 55, 'Мука пшеничная'),
('Хлеб Бородинский', 'Хлеб', 45, 75, 'Мука ржаная'),
('Булка Сдобная', 'Сдоба', 27, 45, 'Мука высшего сорта'),
('Хлеб Ржаной', 'Хлеб', 42, 70, 'Мука ржаная'),
('Пирог Яблочный', 'Кондитерские изделия', 95, 160, 'Мука высшего сорта');

INSERT INTO raw_material_supply (material_name, supplier_name, quantity_kg, price_per_kg, supply_date, expiry_date, employee_id) VALUES
('Мука пшеничная', 'ООО Мукопром', 5000, 42, '2026-10-01', '2027-04-01', 5),
('Мука ржаная', 'ООО Ржаной мир', 3000, 38, '2026-10-03', '2027-04-03', 4),
('Мука высшего сорта', 'ООО Мукопром', 2000, 50, '2026-10-05', '2027-04-05', 2),
('Смесь зерновая', 'АО АгроЗерно', 500, 65, '2026-10-10', '2027-03-10', 1),
('Мука пшеничная', 'ТД Мельник', 4500, 44, '2026-11-12', '2027-05-12', 5),
('Мука ржаная', 'ООО Ржаной мир', 2500, 40, '2026-11-18', '2027-05-18', 4),
('Мука высшего сорта', 'ТД Мельник', 1630, 52, '2026-12-01', '2027-06-01', 2);

INSERT INTO batch (batch_number, production_date, expiry_date, oven_number, shift_number, quality_status, employee_id) VALUES
('П-2026-001', '2026-10-10', '2026-10-14', 'Печь-1', 1, 'Проверен', 1),
('П-2026-002', '2026-10-18', '2026-10-22', 'Печь-2', 2, 'Проверен', 2),
('П-2026-003', '2026-11-05', '2026-11-09', 'Печь-3', 1, 'Проверен', 3),
('П-2026-004', '2026-11-14', '2026-11-18', 'Печь-1', 2, 'Проверен', 5),
('П-2026-005', '2026-11-20', '2026-11-24', 'Печь-2', 3, 'Брак', 6),
('П-2026-006', '2026-12-01', '2026-12-05', 'Печь-1', 1, 'Проверен', 1),
('П-2026-007', '2026-12-01', '2026-12-03', 'Печь-3', 2, 'Проверен', 3),
('П-2026-008', '2026-12-02', '2026-12-06', 'Печь-2', 1, 'Принят', 2),
('П-2026-009', '2026-12-02', '2026-12-05', 'Печь-1', 3, 'Брак', 6);

INSERT INTO production (batch_number, product_id, raw_material_quantity, order_quantity, customer_name, editor_id)
SELECT v.batch_number, v.product_id, v.raw_qty, v.order_qty, v.customer, u.user_id
FROM (VALUES
    ('П-2026-001', 1, 1800, 6000, 'Магазин Заря', 1),
    ('П-2026-001', 2, 1400, 5000, 'Магазин Заря', 2),
    ('П-2026-002', 3, 1100, 3500, 'Супермаркет Юг', 2),
    ('П-2026-002', 4, 900,  4000, 'Пекарня Север', 1),
    ('П-2026-003', 1, 1650, 5500, 'ТД Хлебный', 1),
    ('П-2026-003', 6, 800,  2000, 'Кофейня Утро', 2),
    ('П-2026-004', 5, 1200, 4000, 'Супермаркет Юг', 2),
    ('П-2026-004', 2, 1250, 4500, 'Сеть Продукты+', 1),
    ('П-2026-006', 1, 1950, 6500, 'Магазин Заря', 1),
    ('П-2026-006', 3, 1250, 4000, 'ТД Хлебный', 2),
    ('П-2026-007', 6, 850,  2200, 'Кофейня Утро', 2),
    ('П-2026-008', 4, 1000, 4500, 'Пекарня Север', 1),
    ('П-2026-008', 5, 1050, 3500, 'Сеть Продукты+', 2)
) AS v(batch_number, product_id, raw_qty, order_qty, customer, u_id)
JOIN users u ON u.user_id = v.u_id;

UPDATE batch
SET quality_status = 'Отправлен'
WHERE batch_number IN ('П-2026-001', 'П-2026-002', 'П-2026-003', 'П-2026-004');

CALL sp_insert_defect_loss('П-2026-005', 'Мука пшеничная', 150, 'Нарушение температурного режима в печи');
CALL sp_insert_defect_loss('П-2026-009', 'Мука ржаная', 120, 'Превышение времени выпечки');

-- Создание ограниченной роли подключения приложения (без прав суперпользователя)
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'bread_app') THEN
        CREATE ROLE bread_app WITH LOGIN PASSWORD 'bread_secure_2026'
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
    END IF;
END
$$;

GRANT CONNECT ON DATABASE bread_factory_rz TO bread_app;
GRANT USAGE ON SCHEMA public TO bread_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO bread_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO bread_app;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA public TO bread_app;
