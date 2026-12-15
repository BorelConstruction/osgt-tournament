module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-003 (variant field np): the sucker test
-- (3 C answers in a row against defector, each with up to 2 tries, so defect)
-- is removed from mk, which also defines the counter copy mk (d + 1), so the
-- copy loses the test too. probe keeps only the first of its 3 probes, whose
-- D answer (punisher) gives the mirror 2 tries instead of 1 at depth 1 and
-- deeper; the second and third probes, and the probe at depth 0, are removed
-- because only the removed test used their answers. Everything else is
-- unchanged.

defector :: Bot
defector = bot (\_ -> pure D)

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n target cf = do
  r <- simulate target cf
  case r of
    Nothing | n > 1 -> simRetry (n - 1) target cf
    _ -> pure r

-- Returns firstResponseWasD
probe :: Bot -> StrategyM Bool
probe opp = do
  r <- simRetry 2 opp defector
  case r of
    Just D -> pure True
    _ -> pure False

mk :: Int -> Bot
mk d = bot $ \opp -> do
  punisher <- if d == 0 then pure False else probe opp
  let tries = if d == 0 then 3 else if punisher then 2 else 1
  r <- simRetry tries opp (mk (d + 1))
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = mk 0
