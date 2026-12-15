-- Select metadata only. An idle row can also result from a cancellation.
SELECT conversation_id, last_user_input_time, step_count,
       CAST(strftime('%s', last_modified_time) AS INTEGER)
FROM conversation_summaries
WHERE status = 'CASCADE_RUN_STATUS_IDLE' AND not_fully_idle = 0 AND killed = 0
  AND parent_conversation_id = '' AND nesting_depth = 0
  AND last_user_input_time > '2000-01-01' AND step_count > 1
  AND lower(source) NOT LIKE '%schedul%' AND lower(source) NOT LIKE '%automat%'
  AND lower(source) NOT LIKE '%subagent%'
