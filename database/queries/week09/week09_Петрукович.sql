-- Роль finance (бухгалтерия)
CREATE ROLE finance;
GRANT USAGE ON SCHEMA public to finance;
-- даем право читать ВСЕ из таблицы платежей, подписок, и курсов (там цена)
GRANT SELECT ON payments, course_subscriptions, courses TO finance;
-- в таблице учителей даем читать только ФИО, id, з/п и почту
GRANT SELECT (teacher_id, first_name, last_name, email, salary) ON teachers TO finance;
-- в таблице студентов даем читать только ФИО, id и почту
GRANT SELECT (student_id, first_name, last_name, email) ON students TO finance;
-- необязательно: явно запрещаем бухгалтерии менять платежи и удалять курсы
REVOKE INSERT, UPDATE, DELETE ON payments, courses, teachers FROM finance;

CREATE USER buhgalter_anna WITH PASSWORD 'brbrpatapim';
GRANT finance TO buhgalter_anna;

-- Проверка под ролью: отчёт по платежам работает
GRANT finance TO postgres;
SET ROLE finance;
-- отчет работает
SELECT p.payment_id,
       c.title                            AS course_title,
       s.first_name || ' ' || s.last_name AS student_name,
       p.amount,
       p.status,
       p.transaction_id
FROM payments p
         JOIN course_subscriptions cs ON cs.subscr_id = p.subscr_id
         JOIN courses c ON c.course_id = cs.course_id
         JOIN students s ON s.student_id = cs.student_id
WHERE p.status = 'paid';
RESET ROLE;

-- удаление записи о платеже НЕ СРАБОТАЕТ (выдаст ошибку permission denied)
SET ROLE finance;
DELETE FROM payments
WHERE payment_id = 1;
RESET ROLE;
