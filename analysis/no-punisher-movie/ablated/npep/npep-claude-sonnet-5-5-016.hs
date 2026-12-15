module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-016 (variant field npep): the
-- sucker test (2 answers within 4 tries against the always-defect bot
-- `bot (\_ -> pure D)`, both C, so defect) is removed with its probes.
-- Everything else is unchanged.

-- collect up to k non-skipped answers using at most n attempts
collect :: Int -> Int -> StrategyM (Maybe Action) -> StrategyM [Action]
collect k n act
  | k <= 0 || n <= 0 = pure []
  | otherwise = do
      r <- act
      case r of
        Nothing -> collect k (n - 1) act
        Just a -> do
          rest <- collect (k - 1) (n - 1) act
          pure (a : rest)

submission :: Bot
submission = bot $ \opp -> do
  ss <- collect 1 2 (simulate opp submission)
  case ss of
    [a] -> pure a
    _ -> pure C
