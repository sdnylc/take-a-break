SELECT h.thread_id, h.turn_id, h.completed_at
FROM main.thread_turns h
WHERE h.status='completed' AND h.completed_at >= ?
  AND EXISTS (
    SELECT 1 FROM meta.threads t
    WHERE (t.thread_source='user' OR
          (t.thread_source IS NULL AND t.source IN ('cli','vscode','appServer')))
      AND t.agent_path IS NULL
      AND (t.id=h.thread_id OR
           (length(h.thread_id)=36
            AND substr(t.rollout_path,-42)=h.thread_id||'.jsonl'
            AND NOT EXISTS (SELECT 1 FROM meta.threads direct WHERE direct.id=h.thread_id)))
  )
