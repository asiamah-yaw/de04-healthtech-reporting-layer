-- Q4 (after): Where does the money come from?
-- Reads the pre-computed monthly revenue. Exact duplicate bill lines are counted once,
-- and bills whose visit does not exist appear under "Unknown" instead of disappearing.
SELECT s.specialty_name, a.month_start AS month, a.revenue, a.bills
FROM reporting.agg_revenue_month a
JOIN reporting.dim_specialty s USING (specialty_sk)
ORDER BY s.specialty_name, a.month_start;