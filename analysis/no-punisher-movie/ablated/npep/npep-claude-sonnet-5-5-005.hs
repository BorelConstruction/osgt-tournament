module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-005 (variant field npep): the
-- sucker test (4 probes against defectB, at least 2 C and no D, so defect) is
-- removed. The 4 probes, their counts nC and nD and defectB are kept, because
-- the cut-off default uses them (no answer from the simulation against
-- submission, retried once, and no answer from any probe: defect).
-- Everything else is unchanged.

defectB :: Bot
defectB = bot (\_ -> pure D)

retry :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
retry n act = do
  r <- act
  case r of
    Nothing | n > 0 -> retry (n - 1) act
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  a <- simulate opp defectB
  b <- simulate opp defectB
  c <- simulate opp defectB
  d <- simulate opp defectB
  let rs = [a, b, c, d]
      nC = length (filter (== Just C) rs)
      nD = length (filter (== Just D) rs)
  r2 <- retry 1 (simulate opp submission)
  case r2 of
    Just D -> pure D
    Nothing | nC + nD == 0 -> pure D
    _ -> pure C
