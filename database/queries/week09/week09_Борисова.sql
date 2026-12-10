-- Создание роли
CREATE ROLE school_student NOLOGIN;

-- Чтение каталога курсов
GRANT USAGE ON SCHEMA public TO school_student;

GRANT SELECT ON categories, courses, lessons, homeworks
    TO school_student;

-- Разрешение сдавать работы
GRANT INSERT, SELECT ON homework_submissions
    TO school_student;

-- Доступ к последовательности
GRANT USAGE, SELECT ON SEQUENCE homework_submissions_submission_id_seq
    TO school_student;

-- Запрет изменения оценок
REVOKE UPDATE ON homework_submissions FROM school_student;