-- создание роли преподавателя

DROP ROLE IF EXISTS school_teacher;
CREATE ROLE school_teacher NOLOGIN;

GRANT USAGE ON SCHEMA public TO school_teacher;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE courses, lessons, homeworks TO school_teacher;

GRANT USAGE, SELECT ON SEQUENCE 
    courses_course_id_seq, 
    lessons_lesson_id_seq, 
    homeworks_homework_id_seq 
TO school_teacher;

GRANT SELECT ON TABLE homework_submissions TO school_teacher;
GRANT UPDATE (grade) ON TABLE homework_submissions TO school_teacher;

GRANT SELECT ON TABLE categories, course_subscriptions TO school_teacher;
GRANT SELECT (student_id, first_name, last_name, email, phone_number) ON TABLE students TO school_teacher;

REVOKE ALL ON TABLE teachers FROM school_teacher;
GRANT SELECT (teacher_id, first_name, last_name, email, phone_number) ON TABLE teachers TO school_teacher;

REVOKE ALL ON TABLE payments FROM school_teacher;



-- проверка

GRANT school_teacher TO CURRENT_USER;
GRANT INSERT ON TABLE audit_log TO school_teacher;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO school_teacher;

SET ROLE school_teacher;

INSERT INTO lessons (position, course_id, title, video_url)
VALUES (9, 1, 'Error Handling and Exceptions', 'https://youtube.com/watch?v=dQw4w9WgXfP')
RETURNING lesson_id, course_id, position, title;

UPDATE homework_submissions
SET grade = 9
WHERE submission_id = 2
RETURNING submission_id, homework_id, student_id, grade;

SELECT teacher_id, first_name, last_name, email FROM teachers LIMIT 3;

SELECT teacher_id, first_name, salary FROM teachers;

SELECT * FROM payments;

DELETE FROM students WHERE student_id = 1;

-- возвращаем исходную роль администратора / владельца БД
RESET ROLE;
