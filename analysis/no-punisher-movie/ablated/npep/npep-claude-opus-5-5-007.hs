module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-007 (variant field npep): the sucker
-- test at depth 0 (`naive`: a C answer against defectBot, then a second
-- probe that is not D, each with up to 3 tries, so defect) and defectBot are
-- removed. The counter copies (mk at depth > 0) never ran the test.
-- Everything else is unchanged.

submission :: Bot
submission = mk 0

-- Retry a simulation up to n times while it returns Nothing.
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n opp cf = do
  r <- simulate opp cf
  case r of
    Nothing | n > 1 -> simRetry (n - 1) opp cf
    _ -> pure r

mk :: Int -> Bot
mk depth = bot $ \opponent -> do
  let top = depth == 0
      tries = if depth < 3 then 3 else 1
      next = mk (depth + 1)
  if top
    then do
      r1 <- simRetry tries opponent next
      r2 <- simRetry tries opponent next
      case (r1, r2) of
        (Just a, Just b) -> pure (if a == b then a else D)
        (Just a, Nothing) -> pure a
        (Nothing, Just b) -> pure b
        (Nothing, Nothing) -> pure C
    else do
      r1 <- simRetry tries opponent next
      case r1 of
        Just a -> pure a
        Nothing -> pure C
