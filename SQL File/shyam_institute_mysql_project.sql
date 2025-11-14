/*=================================================================*
	COACHING INSTITUTE PERFORMANCE
 *=================================================================*/

/*=================================================================*
-- 0. PROJECT SETUP
 *=================================================================*/

CREATE DATABASE shyam_institute;
USE shyam_institute;

SET SQL_SAFE_UPDATES = 0;
SET SQL_SAFE_UPDATES = 1;
/*=================================================================*
-- 1. DATA PREPARATION (tables, constraints, validation checks, cleaning)
 *=================================================================*/

-- =========================
-- 1.2 DATA QUALITY / VALIDATION CHECKS
-- =========================

-- 1.1 Record counts per table
SELECT 'students'   AS table_name, COUNT(*) AS row_count FROM students
UNION ALL SELECT 'courses',   COUNT(*) FROM courses
UNION ALL SELECT 'enrollments', COUNT(*) FROM enrollments
UNION ALL SELECT 'payments',  COUNT(*) FROM payments
UNION ALL SELECT 'placements',COUNT(*) FROM placements;

-- 1.2 Duplicate checks (potential data issues)

-- Duplicate phone numbers
SELECT phone_number, COUNT(*) AS cnt
FROM students
GROUP BY phone_number
HAVING cnt > 1;

-- Duplicate email IDs (excluding NULL)
SELECT email, COUNT(*) AS cnt
FROM students
WHERE email IS NOT NULL
GROUP BY email
HAVING cnt > 1;

-- A student enrolled multiple times in the same course (could be valid or not)
SELECT student_id, course_id, COUNT(*) AS enrollments_count
FROM enrollments
GROUP BY student_id, course_id
HAVING enrollments_count > 1;

-- 1.3 NULL / Missing critical data

-- Students missing phone or registration date
SELECT *
FROM students
WHERE phone_number IS NULL
   OR registration_date IS NULL;

-- Enrollments missing foreign keys
SELECT *
FROM enrollments
WHERE student_id IS NULL
   OR course_id IS NULL;

-- Payments missing key fields
SELECT *
FROM payments
WHERE student_id IS NULL
   OR course_id IS NULL
   OR payment_date IS NULL
   OR amount_paid IS NULL;

-- 1.4 Date sanity checks

-- Registration date before DOB (unlikely)
SELECT *
FROM students
WHERE dob IS NOT NULL
  AND registration_date < dob;

-- Enrollment date before registration date
SELECT e.*
FROM enrollments e
JOIN students s ON s.student_id = e.student_id
WHERE e.enrollment_date < s.registration_date;

-- Payment date before enrollment date (basic check using latest-enrollment per student-course)
SELECT p.*
FROM payments p
JOIN (
    SELECT student_id, course_id, MIN(enrollment_date) AS first_enrollment_date
    FROM enrollments
    GROUP BY student_id, course_id
) e ON e.student_id = p.student_id AND e.course_id = p.course_id
WHERE p.payment_date < e.first_enrollment_date;

-- 1.5 Orphaned foreign keys (should not happen if FKs enforced)

-- Enrollments referencing non-existing students
SELECT e.*
FROM enrollments e
LEFT JOIN students s ON s.student_id = e.student_id
WHERE s.student_id IS NULL;

-- Payments referencing non-existing courses
SELECT p.*
FROM payments p
LEFT JOIN courses c ON c.course_id = p.course_id
WHERE c.course_id IS NULL;

-- =========================
-- 1.2 SAMPLE DATA CLEANING ACTIONS
-- =========================

-- 1.2.1 Trim whitespace in text columns
UPDATE students
SET full_name = TRIM(full_name),
    email      = TRIM(email),
    city       = TRIM(city);

UPDATE courses
SET course_name  = TRIM(course_name),
    category     = TRIM(category),
    trainer_name = TRIM(trainer_name);

-- 1.2.2 Standardize city name capitalization
UPDATE students
SET city = CONCAT(UPPER(LEFT(city,1)), LOWER(SUBSTRING(city,2)))
WHERE city IS NOT NULL;
select * from students;

-- 1.2.3 Ensure no negative fee or payment amount
UPDATE courses
SET fee = ABS(fee)
WHERE fee IS NOT NULL AND fee < 0;

UPDATE payments
SET amount_paid = ABS(amount_paid)
WHERE amount_paid < 0;

-- 1.2.4 Optionally set students with no enrollments to Inactive
UPDATE students s
LEFT JOIN enrollments e ON e.student_id = s.student_id
SET s.status = 'Inactive'
WHERE e.student_id IS NULL;

-- *********************************************************************
-- 2. DATA MODELLING (FK relationships, analytic views)
-- *********************************************************************

-- Relationships:
--   students (1) --- (N) enrollments
--   courses  (1) --- (N) enrollments
--   students (1) --- (N) payments
--   courses  (1) --- (N) payments
--   students (1) --- (N) placements

-- =========================
-- 2.1 ANALYTIC VIEWS
-- =========================

-- 2.1.1 Student overview (basic student profile + counters)
DROP VIEW IF EXISTS vw_student_overview;
CREATE VIEW vw_student_overview AS
SELECT
    s.student_id,
    s.full_name,
    s.gender,
    s.city,
    s.education_level,
    s.registration_date,
    s.status          AS student_status,
    COUNT(DISTINCT e.enrollment_id) AS total_enrollments,
    COUNT(DISTINCT p.payment_id)    AS total_payments,
    COUNT(DISTINCT pl.placement_id) AS total_placements
FROM students s
LEFT JOIN enrollments e ON e.student_id = s.student_id
LEFT JOIN payments p    ON p.student_id = s.student_id
LEFT JOIN placements pl ON pl.student_id = s.student_id
GROUP BY
    s.student_id,
    s.full_name,
    s.gender,
    s.city,
    s.education_level,
    s.registration_date,
    s.status;

-- 2.1.2 Course performance view
DROP VIEW IF EXISTS vw_course_performance;
CREATE VIEW vw_course_performance AS
SELECT
    c.course_id,
    c.course_name,
    c.category,
    c.duration_months,
    c.fee,
    c.trainer_name,
    COUNT(DISTINCT e.enrollment_id) AS total_enrollments,
    COUNT(DISTINCT CASE WHEN e.completion_status = 'Completed' THEN e.enrollment_id END) AS completed_enrollments,
    AVG(e.marks_percentage) AS avg_marks,
    COUNT(DISTINCT CASE WHEN p.payment_status = 'Success' THEN p.payment_id END) AS total_successful_payments,
    SUM(CASE WHEN p.payment_status = 'Success' THEN p.amount_paid ELSE 0 END) AS total_revenue
FROM courses c
LEFT JOIN enrollments e ON e.course_id = c.course_id
LEFT JOIN payments p    ON p.course_id = c.course_id
GROUP BY
    c.course_id,
    c.course_name,
    c.category,
    c.duration_months,
    c.fee,
    c.trainer_name;

-- 2.1.3 Placement outcomes view
DROP VIEW IF EXISTS vw_placement_outcomes;
CREATE VIEW vw_placement_outcomes AS
SELECT
    s.student_id,
    s.full_name,
    s.city,
    s.education_level,
    pl.placement_id,
    pl.exam_name,
    pl.post_name,
    pl.department,
    pl.placement_date,
    pl.salary
FROM placements pl
JOIN students s ON s.student_id = pl.student_id;

-- 2.1.4 Student value (total fees paid, first & last payment)
DROP VIEW IF EXISTS vw_student_value;
CREATE VIEW vw_student_value AS
SELECT
    s.student_id,
    s.full_name,
    s.city,
    s.education_level,
    s.status AS student_status,
    COUNT(CASE WHEN p.payment_status = 'Success' THEN p.payment_id END) AS successful_payments,
    SUM(CASE WHEN p.payment_status = 'Success' THEN p.amount_paid ELSE 0 END) AS total_amount_paid,
    MIN(p.payment_date) AS first_payment_date,
    MAX(p.payment_date) AS last_payment_date
FROM students s
LEFT JOIN payments p ON p.student_id = s.student_id
GROUP BY
    s.student_id,
    s.full_name,
    s.city,
    s.education_level,
    s.status;

-- *********************************************************************
-- 3. DATA ANALYSIS (KPI queries, churn, revenue, segmentation)
-- *********************************************************************

-- =========================
-- 3.1 INSTITUTE-LEVEL KPIs
-- =========================

-- 3.1.1 Total active students
SELECT COUNT(*) AS total_active_students
FROM students
WHERE status IN ('Active','Completed');

-- 3.1.2 Students by status
SELECT status, COUNT(*) AS cnt
FROM students
GROUP BY status;

-- 3.1.3 Total number of enrollments and distinct courses
SELECT
    COUNT(*) AS total_enrollments,
    COUNT(DISTINCT course_id) AS distinct_courses_offered
FROM enrollments;

-- 3.1.4 Total revenue (all time)
SELECT
    SUM(CASE WHEN payment_status = 'Success' THEN amount_paid ELSE 0 END) AS total_revenue
FROM payments;

-- 3.1.5 Monthly revenue trend (last 12 months)
SELECT
    DATE_FORMAT(payment_date, '%Y-%m') AS year_months,
    SUM(CASE WHEN payment_status = 'Success' THEN amount_paid ELSE 0 END) AS monthly_revenue
FROM payments
WHERE payment_date >= DATE_SUB(CURDATE(), INTERVAL 12 MONTH)
GROUP BY DATE_FORMAT(payment_date, '%Y-%m')
ORDER BY year_months;

-- =========================
-- 3.2 COURSE ANALYSIS
-- =========================

-- 3.2.1 Top 5 courses by revenue
SELECT *
FROM vw_course_performance
ORDER BY total_revenue DESC
LIMIT 5;

-- 3.2.2 Top 5 courses by enrollments
SELECT *
FROM vw_course_performance
ORDER BY total_enrollments DESC
LIMIT 5;

-- 3.2.3 Course completion rate
SELECT
    course_id,
    course_name,
    total_enrollments,
    completed_enrollments,
    ROUND(completed_enrollments / NULLIF(total_enrollments,0) * 100, 2) AS completion_rate_pct
FROM vw_course_performance
ORDER BY completion_rate_pct DESC;

-- =========================
-- 3.3 STUDENT SEGMENTATION & CHURN
-- =========================

-- 3.3.1 Student count by city & education level
SELECT
    city,
    education_level,
    COUNT(*) AS student_count
FROM students
GROUP BY city, education_level
ORDER BY city, education_level;

-- 3.3.2 High value students (top 10 by total_amount_paid)
SELECT *
FROM vw_student_value
ORDER BY total_amount_paid DESC
LIMIT 10;

-- 3.3.3 Potential churn: students with no payment in last 6 months
SELECT
    sv.student_id,
    sv.full_name,
    sv.city,
    sv.student_status,
    sv.total_amount_paid,
    sv.last_payment_date
FROM vw_student_value sv
WHERE sv.last_payment_date IS NULL
   OR sv.last_payment_date < DATE_SUB(CURDATE(), INTERVAL 6 MONTH)
ORDER BY sv.last_payment_date;

-- =========================
-- 3.4 PLACEMENT ANALYSIS
-- =========================

-- 3.4.1 Total placed vs not placed students
SELECT
    'Placed' AS category,
    COUNT(DISTINCT student_id) AS student_count
FROM placements
UNION ALL
SELECT
    'Not Placed' AS category,
    COUNT(*) - COUNT(DISTINCT pl.student_id) AS student_count
FROM students s
LEFT JOIN placements pl ON pl.student_id = s.student_id;

-- 3.4.2 Average salary by exam_name
SELECT
    exam_name,
    AVG(salary) AS avg_salary,
    COUNT(*)    AS placements_count
FROM placements
GROUP BY exam_name
ORDER BY avg_salary DESC;

-- 3.4.3 Placements by department
SELECT
    department,
    COUNT(*) AS placements_count
FROM placements
GROUP BY department
ORDER BY placements_count DESC;

-- *********************************************************************
-- 4. PRESENTATION 
-- *********************************************************************

-- =========================
-- 4.1 DIMENSION & FACT VIEWS
-- =========================

-- Student dimension
DROP VIEW IF EXISTS vw_dim_student;
CREATE VIEW vw_dim_student AS
SELECT
    student_id,
    full_name,
    gender,
    dob,
    city,
    registration_date,
    education_level,
    status
FROM students;

-- Course dimension
DROP VIEW IF EXISTS vw_dim_course;
CREATE VIEW vw_dim_course AS
SELECT
    course_id,
    course_name,
    category,
    duration_months,
    fee,
    trainer_name,
    start_date,
    end_date
FROM courses;

-- Enrollment fact
DROP VIEW IF EXISTS vw_fact_enrollment;
CREATE VIEW vw_fact_enrollment AS
SELECT
    e.enrollment_id,
    e.student_id,
    e.course_id,
    DATE(e.enrollment_date) AS enrollment_date,
    e.completion_status,
    e.marks_percentage
FROM enrollments e;

-- Payment fact
DROP VIEW IF EXISTS vw_fact_payment;
CREATE VIEW vw_fact_payment AS
SELECT
    payment_id,
    student_id,
    course_id,
    DATE(payment_date) AS payment_date,
    amount_paid,
    payment_method,
    payment_status
FROM payments;

-- Placement fact
DROP VIEW IF EXISTS vw_fact_placement;
CREATE VIEW vw_fact_placement AS
SELECT
    placement_id,
    student_id,
    exam_name,
    post_name,
    department,
    DATE(placement_date) AS placement_date,
    salary
FROM placements;

-- =========================
-- 4.2 MONTHLY REVENUE SUMMARY TABLE (for dashboards)
-- =========================

DROP TABLE IF EXISTS fact_monthly_revenue;
CREATE TABLE fact_monthly_revenue (
    year_month CHAR(7) PRIMARY KEY,    -- 'YYYY-MM'
    total_revenue           DECIMAL(18,2),
    successful_transactions INT
) ENGINE=InnoDB;

-- Initial load
INSERT INTO fact_monthly_revenue (year_month, total_revenue, successful_transactions)
SELECT
    DATE_FORMAT(payment_date, '%Y-%m') AS year_month,
    SUM(CASE WHEN payment_status = 'Success' THEN amount_paid ELSE 0 END) AS total_revenue,
    COUNT(CASE WHEN payment_status = 'Success' THEN 1 END)                AS successful_transactions
FROM payments
GROUP BY DATE_FORMAT(payment_date, '%Y-%m');

-- *********************************************************************
-- 5. IMPROVEMENTS (indexes, stored procedures, events, risk flags)
-- *********************************************************************

-- 5.1 ADDITIONAL INDEXES FOR PERFORMANCE

-- Fast filter students by city & status
CREATE INDEX idx_students_city_status
    ON students (city, status);

-- Fast course search by category & trainer
CREATE INDEX idx_courses_cat_trainer
    ON courses (category, trainer_name);

-- Payments by method & date range
CREATE INDEX idx_pay_method_date
    ON payments (payment_method, payment_date);

-- 5.2 STORED PROCEDURE TO REFRESH MONTHLY REVENUE SUMMARY

DROP PROCEDURE IF EXISTS sp_refresh_monthly_revenue;
DELIMITER $$
CREATE PROCEDURE sp_refresh_monthly_revenue()
BEGIN
    TRUNCATE TABLE fact_monthly_revenue;

    INSERT INTO fact_monthly_revenue (year_month, total_revenue, successful_transactions)
    SELECT
        DATE_FORMAT(payment_date, '%Y-%m') AS year_month,
        SUM(CASE WHEN payment_status = 'Success' THEN amount_paid ELSE 0 END) AS total_revenue,
        COUNT(CASE WHEN payment_status = 'Success' THEN 1 END)                AS successful_transactions
    FROM payments
    GROUP BY DATE_FORMAT(payment_date, '%Y-%m');
END$$
DELIMITER ;

-- 5.3 OPTIONAL EVENT TO AUTO-REFRESH SUMMARY MONTHLY (if event_scheduler=ON)

DROP EVENT IF EXISTS ev_refresh_monthly_revenue;
DELIMITER $$
CREATE EVENT ev_refresh_monthly_revenue
ON SCHEDULE EVERY 1 MONTH
STARTS CURRENT_DATE + INTERVAL 1 MONTH
DO
    CALL sp_refresh_monthly_revenue();
$$
DELIMITER ;

-- 5.4 RISK FLAGS (CHURN / PAYMENT RISK)

DROP TABLE IF EXISTS student_risk_flags;
CREATE TABLE student_risk_flags (
    student_id INT PRIMARY KEY,
    risk_level ENUM('Low','Medium','High'),
    reason     VARCHAR(255),
    updated_at DATETIME
) ENGINE=InnoDB;

DROP PROCEDURE IF EXISTS sp_refresh_student_risk;
DELIMITER $$
CREATE PROCEDURE sp_refresh_student_risk()
BEGIN
    TRUNCATE TABLE student_risk_flags;

    INSERT INTO student_risk_flags (student_id, risk_level, reason, updated_at)
    SELECT
        sv.student_id,
        CASE
            WHEN sv.last_payment_date IS NULL THEN 'High'
            WHEN sv.last_payment_date < DATE_SUB(CURDATE(), INTERVAL 365 DAY) THEN 'High'
            WHEN sv.last_payment_date < DATE_SUB(CURDATE(), INTERVAL 180 DAY) THEN 'Medium'
            ELSE 'Low'
        END AS risk_level,
        CASE
            WHEN sv.last_payment_date IS NULL THEN 'No payment history'
            WHEN sv.last_payment_date < DATE_SUB(CURDATE(), INTERVAL 365 DAY) THEN 'No payments in >365 days'
            WHEN sv.last_payment_date < DATE_SUB(CURDATE(), INTERVAL 180 DAY) THEN 'No payments in >180 days'
            ELSE 'Recent payer'
        END AS reason,
        NOW() AS updated_at
    FROM vw_student_value sv;
END$$
DELIMITER ;

-- *********************************************************************
-- END OF SCRIPT
-- *********************************************************************
