-- Synthetic sessions only. effective_at describes when a plan changed, not
-- the date on which the speaking practice itself is scheduled.
BEGIN;
SET LOCAL TIME ZONE 'Asia/Shanghai';

DO $$
DECLARE
    first_chat constant uuid := '00000000-0000-4000-8000-000000000001';
    next_chat  constant uuid := '00000000-0000-4000-8000-000000000002';
    plan_key constant text := 'roommate/speaking_practice';
    plan_v1 constant uuid := '00000000-0000-4000-8000-000000000011';
    plan_v2 constant uuid := '00000000-0000-4000-8000-000000000012';
    cancel_event constant uuid := '00000000-0000-4000-8000-000000000013';
    first_time constant timestamptz := '2026-12-01 19:00+08';
    change_time constant timestamptz := '2026-12-04 19:00+08';
    cancel_time constant timestamptz := '2026-12-06 19:00+08';
    test_case record;
    actual record;
BEGIN
    -- An older event can arrive after a newer one, for example after a device reconnects.
    PERFORM vela.record_fact(plan_v2, next_chat, plan_key, change_time, '2026-12-09');
    PERFORM vela.record_fact(plan_v1, first_chat, plan_key, first_time, '2026-12-05');
    PERFORM vela.record_fact(plan_v2, next_chat, plan_key, change_time, '2026-12-09');
    PERFORM vela.record_fact(cancel_event, next_chat, plan_key, cancel_time, NULL);
    PERFORM vela.record_fact(cancel_event, next_chat, plan_key, cancel_time, NULL);

    IF (SELECT count(*) FROM vela.fact_event) <> 3 THEN
        RAISE EXCEPTION 'A delivery retry duplicated an event';
    END IF;

    FOR test_case IN SELECT * FROM (VALUES
        ('before first mention', plan_key, first_time - interval '1 second', NULL::text, NULL::uuid),
        ('original plan', plan_key, first_time, '2026-12-05', first_chat),
        ('before rescheduling', plan_key, change_time - interval '1 second', '2026-12-05', first_chat),
        ('updated plan', plan_key, change_time, '2026-12-09', next_chat),
        ('unknown person', 'classmate/speaking_practice', change_time, NULL, NULL),
        ('cancelled plan', plan_key, cancel_time, NULL, NULL)
    ) AS cases(label, fact_key, as_of, expected_value, expected_source)
    LOOP
        SELECT * INTO actual FROM vela.recall_fact(test_case.fact_key, test_case.as_of);
        IF FOUND IS DISTINCT FROM (test_case.expected_value IS NOT NULL)
           OR actual.fact_value IS DISTINCT FROM test_case.expected_value
           OR actual.source_session_id IS DISTINCT FROM test_case.expected_source THEN
            RAISE EXCEPTION 'Failed: %', test_case.label;
        END IF;
        RAISE NOTICE 'PASS: %', test_case.label;
    END LOOP;

    BEGIN
        PERFORM vela.record_fact(plan_v1, first_chat, plan_key, first_time, '周日');
        RAISE EXCEPTION 'A reused event ID accepted a different value';
    EXCEPTION WHEN SQLSTATE '22000' THEN
        RAISE NOTICE 'PASS: conflicting retry rejected';
    END;

    BEGIN
        PERFORM vela.record_fact(gen_random_uuid(), next_chat, plan_key, change_time, '周一');
        RAISE EXCEPTION 'Ambiguous effective time accepted';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'PASS: ambiguous effective time rejected';
    END;
END;
$$;

ROLLBACK;
