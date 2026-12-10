-- Роль finance (бухгалтерия)
-- читает подписки и платежи, не видит пароли и персональные данные студентов [CREATE ROLE + GRANT/REVOKE]
CREATE ROLE finance;
GRANT USAGE ON SCHEMA public to finance;
GRANT SELECT ON payments

-- Проверка под ролью: отчёт по платежам работает
-- чтение password_hash и изменение оценок запрещены [SET ROLE, проверка прав]