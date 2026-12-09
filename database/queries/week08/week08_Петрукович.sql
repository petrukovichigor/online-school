-- p_ — parameter (параметр, который передаётся в процедуру извне)
-- v_ — variable (локальная переменная, которая объявляется в блоке DECLARE для внутренних расчётов)
-- 1. ФУНКЦИЯ: сколько студент заплатил за все свои курсы (профиль студента)
DROP FUNCTION IF EXISTS student_total_paid(INTEGER);

CREATE OR REPLACE FUNCTION student_total_paid(p_student_id INTEGER)
    RETURNS DECIMAL(10, 2)
    LANGUAGE plpgsql
    STABLE
AS
$$
BEGIN
    RETURN (SELECT COALESCE(SUM(p.amount), 0)
            FROM payments p
                     JOIN course_subscriptions s ON s.subscr_id = p.subscr_id
            WHERE s.student_id = p_student_id
              AND p.status = 'paid');
END;
$$;

SELECT student_total_paid(1);

SELECT st.student_id, st.first_name, st.last_name, student_total_paid(st.student_id) AS total_paid
FROM students st
ORDER BY total_paid DESC, st.student_id
LIMIT 10;


-- 2. ПРОЦЕДУРА: записать студента на курс (подписка и платёж перевести в статус 'pending')
DROP PROCEDURE IF EXISTS enroll_student(INTEGER, INTEGER);

CREATE PROCEDURE enroll_student(p_student_id INTEGER, p_course_id INTEGER)
    LANGUAGE plpgsql
AS
$$
DECLARE
    v_price     DECIMAL(10, 2);
    v_subscr_id INTEGER;
    v_status    VARCHAR(10);
BEGIN
    IF NOT EXISTS (SELECT 1 FROM students WHERE student_id = p_student_id) THEN
        RAISE EXCEPTION 'Student % does not exist', p_student_id;
    END IF;

    SELECT price INTO v_price FROM courses WHERE course_id = p_course_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course % does not exist', p_course_id;
    END IF;

    SELECT subscr_id, status
    INTO v_subscr_id, v_status
    FROM course_subscriptions
    WHERE student_id = p_student_id
      AND course_id = p_course_id;

    IF FOUND THEN
        IF v_status IN ('pending', 'active') THEN
            RAISE EXCEPTION 'Student % is already enrolled in course % (status: %)',
                p_student_id, p_course_id, v_status;
        END IF;

        -- статус 'cancelled': покупка заново, используем ту же подписку и тот же платёж
        UPDATE course_subscriptions SET status = 'pending' WHERE subscr_id = v_subscr_id;

        UPDATE payments
        SET amount         = v_price,
            status         = 'pending',
            transaction_id = NULL
        WHERE subscr_id = v_subscr_id;

    ELSE
        INSERT INTO course_subscriptions (student_id, course_id, status)
        VALUES (p_student_id, p_course_id, 'pending')
        RETURNING subscr_id INTO v_subscr_id;

        INSERT INTO payments (subscr_id, amount, status)
        VALUES (v_subscr_id, v_price, 'pending');
    END IF;
END;
$$;

-- проверка
BEGIN;
CALL enroll_student(1, 2);

SELECT s.subscr_id, s.status AS subscription, p.status AS payment, p.amount, p.transaction_id
FROM course_subscriptions s
         JOIN payments p ON p.subscr_id = s.subscr_id
WHERE s.student_id = 1
  AND s.course_id = 2;

ROLLBACK;

-- 3. ИНДЕКС по подпискам студента (запрос «Мои курсы»)
DROP INDEX IF EXISTS idx_subscriptions_student_covering;

-- Индекса, который содержит status нет, поэтому приходится читать саму таблицу
-- ДО ИМДЕКСА ДЕЛАЕТ Seq Scan
EXPLAIN ANALYZE
SELECT course_id, status
FROM course_subscriptions
WHERE student_id = 1;

-- Ускоряет поиск курсов студента и их статусов (Index Only Scan) + защищает от дублей подписок
CREATE UNIQUE INDEX idx_subscriptions_student_covering
    ON course_subscriptions (student_id, course_id) INCLUDE (status);

-- чтобы сразу увидеть чистый Index Only Scan (Heap Fetches: 0)
VACUUM ANALYZE course_subscriptions;

-- ПОСЛЕ индекса ответ берётся из одного индекса, к таблице база не обращается
EXPLAIN ANALYZE
SELECT course_id, status
FROM course_subscriptions
WHERE student_id = 1;

-- 4. ТРИГГЕР: при возврате платежа подписка автоматически отменяется. Так две таблицы остаются согласованными, даже если платёж
-- вернули вручную UPDATE-запросом из IDE.

DROP TRIGGER IF EXISTS payments_refund_cancels_subscription ON payments;
DROP FUNCTION IF EXISTS cancel_subscription_on_refund();

CREATE FUNCTION cancel_subscription_on_refund()
RETURNS trigger
LANGUAGE plpgsql
AS
$$
BEGIN
    UPDATE course_subscriptions
    SET status = 'cancelled'
    WHERE subscr_id = NEW.subscr_id
      AND status <> 'cancelled';
    RETURN NULL; -- триггер AFTER: возвращаемое значение игнорируется
END;
$$;

CREATE TRIGGER payments_refund_cancels_subscription
    AFTER UPDATE OF status
    ON payments
    FOR EACH ROW
    WHEN (NEW.status = 'refunded' AND OLD.status <> 'refunded') -- можно вместо <> написать IS DISTINCT FROM
EXECUTE FUNCTION cancel_subscription_on_refund();

-- проверка
BEGIN;

UPDATE payments
SET status = 'refunded'
WHERE payment_id = 1
RETURNING payment_id, status, subscr_id;

SELECT s.subscr_id, s.status AS subscription_after_refund
FROM course_subscriptions s
WHERE s.subscr_id = 1;

ROLLBACK;