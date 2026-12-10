-- Функция: средняя оценка студента по его id (карточка студента)
CREATE OR REPLACE FUNCTION get_student_average_grade(
    p_student_id INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    avg_grade NUMERIC;
BEGIN
    SELECT ROUND(AVG(grade), 2)
    INTO avg_grade
    FROM homework_submissions
    WHERE student_id = p_student_id;

    RETURN avg_grade;
END;
$$;


-- Процедура: выставить оценку работе с проверкой диапазона 1-10
CREATE OR REPLACE PROCEDURE set_submission_grade(
    p_submission_id INTEGER,
    p_grade INTEGER
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_grade IS NULL OR p_grade NOT BETWEEN 1 AND 10 THEN
        RAISE EXCEPTION
            'Оценка должна находиться в диапазоне от 1 до 10';
    END IF;

    UPDATE homework_submissions
    SET grade = p_grade
    WHERE submission_id = p_submission_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Работа с ID % не найдена', p_submission_id;
    END IF;
END;
$$;


-- Индекс по студенту в таблице сданных работ (экран «Мои оценки»), с пояснением и проверкой через EXPLAIN
CREATE INDEX idx_homework_submissions_student_id
ON homework_submissions(student_id);

EXPLAIN
SELECT
    hs.student_id,
    c.title AS course_title,
    l.title AS lesson_title,
    h.description AS homework_description,
    hs.grade
FROM homework_submissions hs
JOIN homeworks h ON h.homework_id = hs.homework_id
JOIN lessons l ON l.lesson_id = h.lesson_id
JOIN courses c ON c.course_id = l.course_id
WHERE hs.student_id = 2;


-- Триггер: сдать работу можно только при активной подписке на курс
CREATE OR REPLACE FUNCTION check_active_subscription()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM homeworks h
        JOIN lessons l
            ON l.lesson_id = h.lesson_id
        JOIN course_subscriptions cs
            ON cs.course_id = l.course_id
        WHERE h.homework_id = NEW.homework_id
          AND cs.student_id = NEW.student_id
          AND cs.status = 'active'
    ) THEN
        RAISE EXCEPTION
            'Нельзя сдать работу: у студента нет активной подписки на курс';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_check_active_subscription
BEFORE INSERT ON homework_submissions
FOR EACH ROW
EXECUTE FUNCTION check_active_subscription();