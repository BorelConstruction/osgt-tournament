module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-020 (variant field npep): the sucker
-- test (`alwaysCoopVsDefector`: 4 C answers in a row against defector, each
-- with up to 3 tries, so defect) and defector are removed. Everything else
-- is unchanged.

-- Try a simulation up to n times until it yields a real answer.
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n target cf
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate target cf
      case r of
        Nothing -> simRetry (n - 1) target cf
        _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  m <- simRetry 3 opp submission
  case m of
    Just D -> pure D
    _ -> pure C
