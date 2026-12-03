-- 01_backfill_provider_history.sql - run ONCE, right after the schema is created,
-- before the first refresh. It rebuilds as much provider department history as the
-- clinical data allows (finding F-02), and records how sure we are about each piece.
--
-- What the source gives us:
--   * providers.department_id  = where each provider is NOW (no history kept)
--   * encounters.department_id = where each visit happened, but only from the system
--                                upgrade on 2025-07-01 (empty before that)
-- So, per provider, we follow the visits since the upgrade:
--   * one department throughout          -> one version, confidence high
--   * old department, then a new one      -> move placed after the last visit in the old
--                                           department, confidence medium (the real date
--                                           is somewhere in the window where both appear)
--   * before 2025-07-01                   -> assumed to be the first department seen after
--                                           the upgrade, confidence low (nothing recorded)
-- From now on, refresh.sql keeps history by itself (it notices department changes).

\set ON_ERROR_STOP on
SET search_path TO reporting;

BEGIN;

-- The provider versions point at specialties and departments, so load those first.
INSERT INTO dim_specialty (specialty_sk, specialty_name)
SELECT specialty_id, specialty_name FROM clinical.specialties
ON CONFLICT (specialty_sk) DO UPDATE SET specialty_name = EXCLUDED.specialty_name;
INSERT INTO dim_department (department_sk, department_name, hospital_id, hospital_name)
SELECT department_id, department_name, hospital_id, hospital_name FROM clinical.departments
ON CONFLICT (department_sk) DO UPDATE SET department_name = EXCLUDED.department_name,
    hospital_id = EXCLUDED.hospital_id, hospital_name = EXCLUDED.hospital_name;

DELETE FROM dim_provider WHERE provider_sk <> 0;   -- re-runnable: start the backfill clean

WITH seen AS (          -- each department a provider's visits were recorded in, and when
    SELECT e.provider_id, e.department_id,
           min(e.admission_date) AS first_seen,
           max(e.admission_date) AS last_seen
    FROM clinical.encounters e
    WHERE e.department_id IS NOT NULL
    GROUP BY e.provider_id, e.department_id
), ordered AS (         -- put each provider's departments in the order they first appeared
    SELECT s.*,
           row_number() OVER (PARTITION BY provider_id ORDER BY first_seen, department_id) AS step,
           count(*)     OVER (PARTITION BY provider_id) AS steps,
           lag(last_seen) OVER (PARTITION BY provider_id ORDER BY first_seen, department_id) AS prev_last_seen
    FROM seen s
), versions AS (
    -- (a) before the upgrade: assumed, low confidence
    SELECT p.provider_id, o.department_id,
           coalesce(p.hired_at, DATE '1900-01-01') AS valid_from,
           DATE '2025-06-30'                       AS valid_to,
           'assumed_before_upgrade'                AS history_source,
           'low'                                   AS confidence
    FROM clinical.providers p
    JOIN ordered o ON o.provider_id = p.provider_id AND o.step = 1
    WHERE coalesce(p.hired_at, DATE '1900-01-01') <= DATE '2025-06-30'
    UNION ALL
    -- (b) from the upgrade on: recorded on visits
    SELECT p.provider_id, o.department_id,
           CASE WHEN o.step = 1 THEN greatest(DATE '2025-07-01', coalesce(p.hired_at, DATE '2025-07-01'))
                ELSE o.prev_last_seen + 1 END,
           CASE WHEN o.step = o.steps THEN DATE '9999-12-31'
                ELSE (SELECT n.last_seen FROM ordered n
                      WHERE n.provider_id = o.provider_id AND n.step = o.step) END,
           'recorded_on_visits',
           CASE WHEN o.steps = 1 THEN 'high' ELSE 'medium' END
    FROM clinical.providers p
    JOIN ordered o ON o.provider_id = p.provider_id
    UNION ALL
    -- (c) providers with no visit since the upgrade: only today's department is known
    SELECT p.provider_id, p.department_id, coalesce(p.hired_at, DATE '1900-01-01'), DATE '9999-12-31',
           'assumed_before_upgrade', 'low'
    FROM clinical.providers p
    WHERE NOT EXISTS (SELECT 1 FROM ordered o WHERE o.provider_id = p.provider_id)
)
INSERT INTO dim_provider (provider_id, full_name, specialty_sk, department_sk,
                          valid_from, valid_to, is_current, history_source, confidence)
SELECT v.provider_id, p.full_name,
       coalesce(sp.specialty_sk, 0), coalesce(d.department_sk, 0),
       v.valid_from, v.valid_to, v.valid_to = DATE '9999-12-31',
       v.history_source, v.confidence
FROM versions v
JOIN clinical.providers p ON p.provider_id = v.provider_id
LEFT JOIN dim_specialty  sp ON sp.specialty_sk  = p.specialty_id
LEFT JOIN dim_department d  ON d.department_sk  = v.department_id
ORDER BY v.provider_id, v.valid_from;

COMMIT;

-- What we recovered, by confidence (this is the evidence for ADR-004)
SELECT history_source, confidence, count(*) AS versions, count(DISTINCT provider_id) AS providers
FROM dim_provider WHERE provider_sk <> 0
GROUP BY 1, 2 ORDER BY 1, 2;