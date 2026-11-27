-- ============================================================================
-- Неделя 8. Функции, процедуры, триггеры, индексы. Петрукович
-- Файл запускается сверху вниз. Каждый объект сначала удаляется, поэтому файл можно запускать повторно.
-- Блоки проверки выполняются в BEGIN ... ROLLBACK, поэтому данные после них не меняются.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1. ФУНКЦИЯ: сколько студент заплатил за все свои курсы (профиль студента)
--    Учитываются только платежи со статусом 'paid': pending ещё не оплачен, refunded уже возвращён.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS student_total_paid(INTEGER);

CREATE FUNCTION student_total_paid(p_student_id INTEGER)
RETURNS DECIMAL(10, 2) AS $$
DECLARE
    v_total DECIMAL(10, 2);
BEGIN
    SELECT COALESCE(SUM(p.amount), 0)          -- SUM по пустому набору строк даёт NULL, COALESCE заменяет его на 0
    INTO v_total
    FROM payments p
    JOIN course_subscriptions s ON s.subscr_id = p.subscr_id
    WHERE s.student_id = p_student_id
      AND p.status = 'paid';

    RETURN v_total;
END;
$$ LANGUAGE plpgsql STABLE;

-- проверка: один студент, затем все студенты с суммой (0 у тех, кто ничего не оплачивал)
SELECT student_total_paid(1) AS paid_by_student_1;

SELECT st.student_id, st.first_name, st.last_name, student_total_paid(st.student_id) AS total_paid
FROM students st
ORDER BY total_paid DESC, st.student_id
LIMIT 10;


-- ----------------------------------------------------------------------------
-- 2. ПРОЦЕДУРА: записать студента на курс (подписка и платёж в статусе 'pending')
--    с проверкой повторной записи.
--    - подписка уже pending или active           -> ошибка
--    - подписка cancelled (покупка заново)       -> та же подписка и тот же платёж снова становятся 'pending'
--    - подписки ещё нет                          -> создаются новая подписка и новый платёж
--    Сумма платежа равна цене курса на момент покупки.
--    Оба шага выполняются в одной транзакции: если второй шаг упадёт, первый тоже откатится.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS enroll_student(INTEGER, INTEGER);

CREATE PROCEDURE enroll_student(p_student_id INTEGER, p_course_id INTEGER)
LANGUAGE plpgsql AS $$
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
    WHERE student_id = p_student_id AND course_id = p_course_id;

    IF FOUND THEN
        IF v_status IN ('pending', 'active') THEN
            RAISE EXCEPTION 'Student % is already enrolled in course % (status: %)',
                p_student_id, p_course_id, v_status;
        END IF;

        -- статус 'cancelled': покупка заново, используем ту же подписку и тот же платёж
        UPDATE course_subscriptions SET status = 'pending' WHERE subscr_id = v_subscr_id;

        UPDATE payments
        SET amount = v_price, status = 'pending', transaction_id = NULL
        WHERE subscr_id = v_subscr_id;

        IF NOT FOUND THEN  -- отменённая подписка без платежа (так быть не должно, но на всякий случай)
            INSERT INTO payments (subscr_id, amount) VALUES (v_subscr_id, v_price);
        END IF;
    ELSE
        INSERT INTO course_subscriptions (student_id, course_id)
        VALUES (p_student_id, p_course_id)
        RETURNING subscr_id INTO v_subscr_id;

        INSERT INTO payments (subscr_id, amount) VALUES (v_subscr_id, v_price);
    END IF;
END;
$$;

-- проверка (запускать скриптом; ROLLBACK в конце отменяет все изменения):
BEGIN;

-- студент и курс, которые ещё не связаны
SELECT st.student_id, c.course_id AS free_course_id
FROM students st CROSS JOIN courses c
WHERE NOT EXISTS (SELECT 1 FROM course_subscriptions cs
                  WHERE cs.student_id = st.student_id AND cs.course_id = c.course_id)
ORDER BY st.student_id, c.course_id
LIMIT 1;

-- если найденные выше id отличаются от 1 и 1, подставьте их в вызов
CALL enroll_student(1, 1);

SELECT s.subscr_id, s.status AS subscription, p.status AS payment, p.amount, p.transaction_id
FROM course_subscriptions s JOIN payments p ON p.subscr_id = s.subscr_id
WHERE s.student_id = 1 AND s.course_id = 1;

-- второй вызов должен завершиться ошибкой «уже записан» (ошибка перехватывается, чтобы скрипт продолжил работу):
DO $$
BEGIN
    CALL enroll_student(1, 1);
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Expected error: %', SQLERRM;
END;
$$;

ROLLBACK;


-- ----------------------------------------------------------------------------
-- 3. ИНДЕКС по подпискам студента (запрос «Мои курсы»)
--
--    Запрос «Мои курсы»:  SELECT course_id, status FROM course_subscriptions WHERE student_id = ?
--    Ограничение UNIQUE (student_id, course_id) уже имеет индекс, который находит строки по student_id,
--    но в нём нет колонки status, поэтому для каждой найденной строки база всё равно обращается к таблице.
--    Покрывающий индекс хранит student_id в ключе, а course_id и status внутри себя (INCLUDE),
--    поэтому этот запрос обслуживается одним индексом (Index Only Scan) без чтения таблицы.
--    Цена индекса: дополнительное место и чуть более медленные INSERT/UPDATE в course_subscriptions.
-- ----------------------------------------------------------------------------
DROP INDEX IF EXISTS idx_subscriptions_student_covering;

-- ДО индекса: индекса, который содержит status, нет, поэтому приходится читать саму таблицу
-- (ожидается Seq Scan либо Bitmap Index Scan по subscriptions_student_course_unique и затем Bitmap Heap Scan;
--  какой именно план, зависит от статистики таблицы, в обоих случаях таблица читается).
EXPLAIN ANALYZE
SELECT course_id, status FROM course_subscriptions WHERE student_id = 1;

CREATE INDEX idx_subscriptions_student_covering
    ON course_subscriptions (student_id) INCLUDE (course_id, status);

-- VACUUM помечает страницы таблицы как «полностью видимые», что нужно для Index Only Scan;
-- ANALYZE обновляет статистику.
-- (VACUUM нельзя выполнять внутри транзакции: запускайте в режиме авто-коммита.)
VACUUM ANALYZE course_subscriptions;

-- ПОСЛЕ индекса
-- (ожидается: Index Only Scan using idx_subscriptions_student_covering, Heap Fetches: 0,
--  то есть ответ берётся из одного индекса, к таблице база не обращается).
EXPLAIN ANALYZE
SELECT course_id, status FROM course_subscriptions WHERE student_id = 1;

-- Примечание: на таблице в несколько сотен строк разница во времени крошечная (доли миллисекунды).
-- Работу индекса показывает разница в плане; с ростом таблицы она становится заметнее и по времени.


-- ----------------------------------------------------------------------------
-- 4. ТРИГГЕР: при возврате платежа подписка автоматически отменяется
--    Триггер срабатывает после перевода платежа в статус 'refunded' и ставит связанной
--    подписке статус 'cancelled'. Так две таблицы остаются согласованными, даже если платёж
--    вернули вручную UPDATE-запросом из IDE.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS payments_refund_cancels_subscription ON payments;
DROP FUNCTION IF EXISTS cancel_subscription_on_refund();

CREATE FUNCTION cancel_subscription_on_refund() RETURNS trigger AS $$
BEGIN
    UPDATE course_subscriptions
    SET status = 'cancelled'
    WHERE subscr_id = NEW.subscr_id
      AND status <> 'cancelled';

    RETURN NULL;   -- триггер AFTER: возвращаемое значение игнорируется
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER payments_refund_cancels_subscription
AFTER UPDATE OF status ON payments
FOR EACH ROW
WHEN (NEW.status = 'refunded' AND OLD.status IS DISTINCT FROM 'refunded')
EXECUTE FUNCTION cancel_subscription_on_refund();

-- проверка: возвращаем один оплаченный платёж и смотрим на подписку, затем откатываем всё
BEGIN;

SELECT p.payment_id, p.status AS payment, s.status AS subscription
FROM payments p JOIN course_subscriptions s ON s.subscr_id = p.subscr_id
WHERE p.status = 'paid' AND s.status = 'active'
ORDER BY p.payment_id LIMIT 1;

UPDATE payments SET status = 'refunded'
WHERE payment_id = (SELECT p.payment_id FROM payments p
                    JOIN course_subscriptions s ON s.subscr_id = p.subscr_id
                    WHERE p.status = 'paid' AND s.status = 'active'
                    ORDER BY p.payment_id LIMIT 1)
RETURNING payment_id, status, subscr_id;

SELECT s.subscr_id, s.status AS subscription_after_refund
FROM course_subscriptions s
WHERE s.subscr_id = (SELECT subscr_id FROM payments WHERE status = 'refunded' ORDER BY payment_id LIMIT 1);

ROLLBACK;