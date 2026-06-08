-- ============================================================
-- Инициализация БД: Система управления грузовым автопарком
-- Курсовая работа, вариант 22. Уваров М.А., БИВТ-24-4
-- ============================================================

-- Расширения
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================================
-- Таблица пользователей системы
-- ============================================================
CREATE TABLE IF NOT EXISTS users (
    id          SERIAL PRIMARY KEY,
    name        VARCHAR(100)  NOT NULL,
    email       VARCHAR(255)  NOT NULL UNIQUE,
    password    VARCHAR(255)  NOT NULL,
    role        VARCHAR(20)   NOT NULL DEFAULT 'dispatcher'
                              CHECK (role IN ('admin','manager','dispatcher')),
    "createdAt" TIMESTAMP     NOT NULL DEFAULT NOW()
);

-- ============================================================
-- Таблица грузовиков
-- ============================================================
CREATE TABLE IF NOT EXISTS trucks (
    id              SERIAL PRIMARY KEY,
    "licensePlate"  VARCHAR(20)    NOT NULL UNIQUE,
    brand           VARCHAR(100)   NOT NULL,
    model           VARCHAR(100)   NOT NULL,
    year            INTEGER        NOT NULL,
    capacity        DECIMAL(6,2)   NOT NULL,
    status          VARCHAR(20)    NOT NULL DEFAULT 'active'
                                   CHECK (status IN ('active','repair','inactive')),
    "createdAt"     TIMESTAMP      NOT NULL DEFAULT NOW()
);

-- ============================================================
-- Таблица водителей
-- ============================================================
CREATE TABLE IF NOT EXISTS drivers (
    id                  SERIAL PRIMARY KEY,
    "fullName"          VARCHAR(100)  NOT NULL,
    "licenseNumber"     VARCHAR(20)   NOT NULL UNIQUE,
    "licenseCategory"   VARCHAR(10)   NOT NULL,
    "licenseExpiry"     DATE          NOT NULL,
    phone               VARCHAR(20)   NOT NULL,
    status              VARCHAR(20)   NOT NULL DEFAULT 'available'
                                      CHECK (status IN ('available','on_trip','off_duty')),
    "createdAt"         TIMESTAMP     NOT NULL DEFAULT NOW()
);

-- ============================================================
-- Таблица рейсов
-- ============================================================
CREATE TABLE IF NOT EXISTS trips (
    id              SERIAL PRIMARY KEY,
    "truckId"       INTEGER        REFERENCES trucks(id) ON DELETE SET NULL,
    "driverId"      INTEGER        REFERENCES drivers(id) ON DELETE SET NULL,
    origin          VARCHAR(200)   NOT NULL,
    destination     VARCHAR(200)   NOT NULL,
    "distanceKm"    DECIMAL(8,2)   NOT NULL,
    "cargoWeight"   DECIMAL(6,2)   NOT NULL,
    "departureTime" TIMESTAMP      NOT NULL,
    "arrivalTime"   TIMESTAMP,
    status          VARCHAR(20)    NOT NULL DEFAULT 'planned'
                                   CHECK (status IN ('planned','in_progress','completed','cancelled')),
    "createdAt"     TIMESTAMP      NOT NULL DEFAULT NOW()
);

-- ============================================================
-- Таблица технического обслуживания
-- ============================================================
CREATE TABLE IF NOT EXISTS maintenance_records (
    id              SERIAL PRIMARY KEY,
    "truckId"       INTEGER        REFERENCES trucks(id) ON DELETE CASCADE,
    type            VARCHAR(200)   NOT NULL,
    description     TEXT           NOT NULL,
    cost            DECIMAL(10,2)  NOT NULL,
    "serviceDate"   DATE           NOT NULL,
    "nextServiceKm" INTEGER,
    "createdAt"     TIMESTAMP      NOT NULL DEFAULT NOW()
);

-- ============================================================
-- ПРЕДСТАВЛЕНИЯ (VIEW)
-- ============================================================

-- Представление 1: активные грузовики с числом выполненных рейсов
CREATE OR REPLACE VIEW v_truck_trips_summary AS
SELECT
    t.id,
    t."licensePlate",
    t.brand || ' ' || t.model AS full_name,
    t.capacity,
    t.status,
    COUNT(r.id)                 AS total_trips,
    COALESCE(SUM(r."distanceKm"), 0) AS total_km
FROM trucks t
LEFT JOIN trips r ON r."truckId" = t.id AND r.status = 'completed'
GROUP BY t.id, t."licensePlate", t.brand, t.model, t.capacity, t.status;

-- Представление 2: водители с текущей занятостью
CREATE OR REPLACE VIEW v_driver_activity AS
SELECT
    d.id,
    d."fullName",
    d."licenseNumber",
    d."licenseCategory",
    d.phone,
    d.status,
    COUNT(r.id) AS completed_trips
FROM drivers d
LEFT JOIN trips r ON r."driverId" = d.id AND r.status = 'completed'
GROUP BY d.id, d."fullName", d."licenseNumber", d."licenseCategory", d.phone, d.status;

-- Представление 3: сводка расходов на ТО по грузовикам
CREATE OR REPLACE VIEW v_maintenance_costs AS
SELECT
    t."licensePlate",
    t.brand || ' ' || t.model AS truck_name,
    COUNT(m.id)                AS service_count,
    SUM(m.cost)                AS total_cost,
    MAX(m."serviceDate")       AS last_service_date
FROM trucks t
LEFT JOIN maintenance_records m ON m."truckId" = t.id
GROUP BY t.id, t."licensePlate", t.brand, t.model;

-- ============================================================
-- ФУНКЦИИ
-- ============================================================

-- Функция 1: получить доступных водителей
CREATE OR REPLACE FUNCTION get_available_drivers()
RETURNS TABLE (id INT, "fullName" VARCHAR, "licenseCategory" VARCHAR, phone VARCHAR) AS $$
BEGIN
    RETURN QUERY
    SELECT d.id, d."fullName", d."licenseCategory", d.phone
    FROM drivers d
    WHERE d.status = 'available'
    ORDER BY d."fullName";
END;
$$ LANGUAGE plpgsql;

-- Функция 2: получить грузовики по статусу
CREATE OR REPLACE FUNCTION get_trucks_by_status(p_status VARCHAR)
RETURNS TABLE (id INT, "licensePlate" VARCHAR, brand VARCHAR, model VARCHAR, capacity DECIMAL) AS $$
BEGIN
    RETURN QUERY
    SELECT t.id, t."licensePlate", t.brand, t.model, t.capacity
    FROM trucks t
    WHERE t.status = p_status
    ORDER BY t."licensePlate";
END;
$$ LANGUAGE plpgsql;

-- Функция 3: общая стоимость ТО за период
CREATE OR REPLACE FUNCTION get_maintenance_cost_by_period(
    p_start DATE,
    p_end   DATE
) RETURNS DECIMAL AS $$
DECLARE v_total DECIMAL;
BEGIN
    SELECT COALESCE(SUM(cost), 0) INTO v_total
    FROM maintenance_records
    WHERE "serviceDate" BETWEEN p_start AND p_end;
    RETURN v_total;
END;
$$ LANGUAGE plpgsql;

-- ============================================================
-- ХРАНИМЫЕ ПРОЦЕДУРЫ
-- ============================================================

-- Процедура 1: назначить водителя на рейс и обновить его статус
CREATE OR REPLACE PROCEDURE assign_driver_to_trip(
    p_trip_id   INT,
    p_driver_id INT
) AS $$
BEGIN
    UPDATE trips SET "driverId" = p_driver_id, status = 'in_progress' WHERE id = p_trip_id;
    UPDATE drivers SET status = 'on_trip' WHERE id = p_driver_id;
    COMMIT;
END;
$$ LANGUAGE plpgsql;

-- Процедура 2: завершить рейс и освободить водителя
CREATE OR REPLACE PROCEDURE complete_trip(p_trip_id INT) AS $$
DECLARE v_driver_id INT;
BEGIN
    SELECT "driverId" INTO v_driver_id FROM trips WHERE id = p_trip_id;
    UPDATE trips SET status = 'completed', "arrivalTime" = NOW() WHERE id = p_trip_id;
    IF v_driver_id IS NOT NULL THEN
        UPDATE drivers SET status = 'available' WHERE id = v_driver_id;
    END IF;
    COMMIT;
END;
$$ LANGUAGE plpgsql;

-- Процедура 3: перевести грузовик в ремонт и отменить его плановые рейсы
CREATE OR REPLACE PROCEDURE send_truck_to_repair(p_truck_id INT) AS $$
BEGIN
    UPDATE trucks SET status = 'repair' WHERE id = p_truck_id;
    UPDATE trips SET status = 'cancelled'
    WHERE "truckId" = p_truck_id AND status = 'planned';
    COMMIT;
END;
$$ LANGUAGE plpgsql;

-- ============================================================
-- ТРИГГЕРЫ
-- ============================================================

-- Триггер 1: запрет назначения грузовика на ремонте на рейс
CREATE OR REPLACE FUNCTION check_truck_status_before_trip()
RETURNS TRIGGER AS $$
DECLARE v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM trucks WHERE id = NEW."truckId";
    IF v_status != 'active' THEN
        RAISE EXCEPTION 'Грузовик % не активен (статус: %)', NEW."truckId", v_status;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_truck_before_trip
BEFORE INSERT OR UPDATE ON trips
FOR EACH ROW
WHEN (NEW."truckId" IS NOT NULL)
EXECUTE FUNCTION check_truck_status_before_trip();

-- Триггер 2: запрет назначения недоступного водителя
CREATE OR REPLACE FUNCTION check_driver_status_before_trip()
RETURNS TRIGGER AS $$
DECLARE v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM drivers WHERE id = NEW."driverId";
    IF v_status = 'on_trip' THEN
        RAISE EXCEPTION 'Водитель % уже выполняет рейс', NEW."driverId";
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_driver_before_trip
BEFORE INSERT ON trips
FOR EACH ROW
WHEN (NEW."driverId" IS NOT NULL)
EXECUTE FUNCTION check_driver_status_before_trip();

-- Триггер 3: автоматически обновлять статус грузовика при добавлении ТО
CREATE OR REPLACE FUNCTION set_truck_repair_on_maintenance()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.type ILIKE '%ремонт%' THEN
        UPDATE trucks SET status = 'repair' WHERE id = NEW."truckId";
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_truck_maintenance_status
AFTER INSERT ON maintenance_records
FOR EACH ROW
EXECUTE FUNCTION set_truck_repair_on_maintenance();

-- ============================================================
-- ТЕСТОВЫЕ ДАННЫЕ
-- ============================================================

-- Пользователи (пароли: admin123 / pass123 зашифрованы bcrypt)
INSERT INTO users (name, email, password, role) VALUES
('Администратор Системы', 'admin@fleet.ru',      '$2b$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'admin'),
('Менеджер Парка', 'manager@fleet.ru',           '$2b$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'manager'),
('Диспетчер Иванов', 'dispatcher@fleet.ru',      '$2b$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'dispatcher'),
('Петров Алексей Иванович', 'petrov@fleet.ru',   '$2b$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'dispatcher');

-- Примечание: пароль для всех записей 'password' (bcrypt hash)
-- Для использования укажите реальные bcrypt-хэши через UsersService.create()

-- Грузовики
INSERT INTO trucks ("licensePlate", brand, model, year, capacity, status) VALUES
('А123БВ77', 'КАМАЗ', '65117', 2019, 14.5, 'active'),
('В456ГД77', 'МАЗ', '6501А5-370', 2021, 20.0, 'active'),
('Е789ЖЗ77', 'Volvo', 'FH 460', 2020, 24.0, 'active'),
('И012КЛ77', 'КАМАЗ', '5320', 2017, 8.0, 'repair'),
('М345НО77', 'DAF', 'XF 480', 2022, 22.0, 'active'),
('П678РС77', 'MAN', 'TGX 18.440', 2018, 18.5, 'inactive');

-- Водители
INSERT INTO drivers ("fullName", "licenseNumber", "licenseCategory", "licenseExpiry", phone, status) VALUES
('Сидоров Владимир Петрович',   '7712 345678', 'CE', '2027-06-15', '+7 (916) 123-45-67', 'available'),
('Козлов Андрей Николаевич',    '7712 876543', 'C',  '2026-03-20', '+7 (926) 234-56-78', 'available'),
('Морозов Сергей Александрович','7723 111222', 'CE', '2028-11-30', '+7 (936) 345-67-89', 'on_trip'),
('Новиков Дмитрий Игоревич',    '7734 333444', 'CE', '2025-08-10', '+7 (946) 456-78-90', 'available'),
('Волков Игорь Семёнович',      '7745 555666', 'C',  '2026-12-01', '+7 (956) 567-89-01', 'off_duty');

-- Рейсы
INSERT INTO trips ("truckId", "driverId", origin, destination, "distanceKm", "cargoWeight", "departureTime", "arrivalTime", status) VALUES
(1, 1, 'Москва, склад №1',     'Санкт-Петербург, ТК «Парнас»', 710.5, 12.0, '2024-11-20 06:00:00', '2024-11-20 18:30:00', 'completed'),
(2, 2, 'Москва, МКА',          'Нижний Новгород, порт',         400.0, 18.5, '2024-11-21 07:00:00', '2024-11-21 15:00:00', 'completed'),
(3, 3, 'Москва, Южный порт',   'Воронеж, СТЗ',                  520.0, 22.0, '2024-11-25 08:00:00', NULL, 'in_progress'),
(5, 4, 'Москва, Серпуховской', 'Тула, завод «Октава»',           185.0, 15.0, '2024-12-01 09:00:00', NULL, 'planned'),
(1, 1, 'Москва, ТЦ «Фили»',   'Ярославль, склад А',             280.0,  9.5, '2024-12-05 06:30:00', NULL, 'planned');

-- Записи ТО
INSERT INTO maintenance_records ("truckId", type, description, cost, "serviceDate", "nextServiceKm") VALUES
(1, 'ТО-2',           'Плановое техническое обслуживание: замена масла и фильтров, проверка тормозной системы', 28500.00, '2024-10-15', 250000),
(2, 'Замена шин',     'Замена всех 6 задних шин на новые Michelin X Multi Energy', 72000.00, '2024-10-20', NULL),
(4, 'Ремонт двигателя','Капитальный ремонт двигателя: замена поршневой группы, прокладок ГБЦ', 185000.00, '2024-11-01', 300000),
(3, 'ТО-1',           'Замена масла, воздушного и масляного фильтра', 15000.00, '2024-11-10', 220000),
(5, 'ТО-3',           'Полное техническое обслуживание: замена ремня ГРМ, всех жидкостей', 45000.00, '2024-11-15', 350000),
(6, 'Консервация',    'Подготовка к длительному хранению: обработка кузова, слив жидкостей', 12000.00, '2024-09-01', NULL);
