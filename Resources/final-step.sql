-- Antigravity 2.40.1: final planner response (15), successfully done (3).
-- Reject partial writes, pending tools, cancellations and errors.
SELECT idx FROM steps
WHERE idx = (SELECT max(idx) FROM steps)
  AND step_type = 15 AND status = 3 AND coalesce(length(error_details),0) = 0
