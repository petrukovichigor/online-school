-- 1. Функция: выручка курса по его id

CREATE OR REPLACE FUNCTION get_course_revenue(p_course_id INTEGER)
RETURNS DECIMAL(10, 2)
LANGUAGE plpgsql
AS $$
DECLARE
    v_total_revenue DECIMAL(10, 2);
BEGIN
    SELECT COALESCE(SUM(payments.amount), 0.00)
    INTO v_total_revenue
    FROM payments
    JOIN course_subscriptions 
        ON payments.subscr_id = course_subscriptions.subscr_id
    WHERE course_subscriptions.course_id = p_course_id
      AND payments.status = 'paid';

    RETURN v_total_revenue;
END;
$$;

-- Пример вызова функции
SELECT get_course_revenue(1) AS course_1_revenue;

SELECT 
    courses.course_id,
    courses.title,
    get_course_revenue(courses.course_id) AS total_revenue
FROM courses
ORDER BY total_revenue DESC;

-- 2. Процедура: добавить урок в конец курса с автоматическим расчётом позиции

CREATE OR REPLACE PROCEDURE add_lesson_to_end(
    p_course_id INTEGER,
    p_title VARCHAR(150),
    p_video_url VARCHAR(500)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_next_position INTEGER;
BEGIN
    -- 1. Проверяем, существует ли курс с таким ID
    IF NOT EXISTS (SELECT 1 FROM courses WHERE courses.course_id = p_course_id) THEN
        RAISE EXCEPTION 'Курс с ID % не найден', p_course_id;
    END IF;

    -- 2. Проверяем формат ссылки YouTube ДО вставки (чтобы при ошибке не тратить счётчик SERIAL)
    IF p_video_url !~ '^https://(www\.)?(youtube\.com|youtu\.be)/' THEN
        RAISE EXCEPTION 'Некорректная ссылка на YouTube: %. Ссылка должна начинаться с https://youtube.com или https://youtu.be', p_video_url;
    END IF;

    -- 3. Находим максимальную текущую позицию урока в курсе и прибавляем 1
    SELECT COALESCE(MAX(lessons.position), 0) + 1
    INTO v_next_position
    FROM lessons
    WHERE lessons.course_id = p_course_id;

    -- 4. Вставляем новый урок в конец курса
    INSERT INTO lessons (position, course_id, title, video_url)
    VALUES (v_next_position, p_course_id, p_title, p_video_url);
END;

-- Пример вызова процедуры (добавит 5-й урок в курс с id = 1):
CALL public.add_lesson_to_end(1, 'Итоговый проект: разбор ошибок', 'https://youtube.com/watch?v=dQw4w9WgXcQ');

-- Проверка, что урок добавился с правильной позицией:
SELECT lesson_id, position, course_id, title, video_url
FROM lessons
WHERE course_id = 1
ORDER BY position;



-- 3. Индекс по преподавателю в таблице курсов (запрос «Мои курсы»),
-- с пояснением и проверкой через EXPLAIN [индекс]

-- Шаг 1. Проверка плана выполнения ДО создания индекса:
EXPLAIN ANALYZE
SELECT course_id, title, price, category_id
FROM courses
WHERE teacher_id = 1;

-- Шаг 2. Создание индекса:

CREATE INDEX IF NOT EXISTS idx_courses_teacher_id
ON courses (teacher_id);

-- Шаг 3. Проверка плана выполнения ПОСЛЕ создания индекса:

SET enable_seqscan = off;

EXPLAIN ANALYZE
SELECT course_id, title, price, category_id
FROM courses
WHERE teacher_id = 1;

SET enable_seqscan = on;



-- 4. Триггер: нельзя удалить курс, на который есть активные подписки 

-- Шаг 1. Создаём триггерную функцию:
CREATE OR REPLACE FUNCTION prevent_course_delete_with_active_subs()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM course_subscriptions
        WHERE course_subscriptions.course_id = OLD.course_id
          AND course_subscriptions.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Нельзя удалить курс "%" (ID = %), так как на него есть активные подписки студентов!',
            OLD.title, OLD.course_id;
    END IF;

    RETURN OLD;
END;
$$;

-- Шаг 2. Привязываем триггер к таблице courses перед удалением:
DROP TRIGGER IF EXISTS trg_prevent_course_delete ON courses;

CREATE TRIGGER trg_prevent_course_delete
BEFORE DELETE ON courses
FOR EACH ROW
EXECUTE FUNCTION prevent_course_delete_with_active_subs();

-- Пример проверки работы триггера:
DELETE FROM courses WHERE course_id = 1;

