-- NAMUL INVESTMENT LAB: remove unsupported US equities and ETFs from the active market.
-- Keep asset rows, quotes, history, watchlists, positions and ledger references intact.
-- This prevents new market discovery/trading without destroying historical records.

UPDATE public.namul_investment_assets
SET is_active = false,
    updated_at = now()
WHERE market IN ('NYSE', 'NASDAQ', 'GLOBAL_ETF')
  AND is_active = true;

-- Verify the result after applying:
-- SELECT market, count(*) AS active_assets
-- FROM public.namul_investment_assets
-- WHERE market IN ('NYSE', 'NASDAQ', 'GLOBAL_ETF') AND is_active = true
-- GROUP BY market;
