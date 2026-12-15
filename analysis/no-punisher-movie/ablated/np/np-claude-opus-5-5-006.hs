module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-006 (variant field np): the sucker test
-- (`coopsWithDefector`: 3 C answers in a row against defectBot, each with up
-- to 2 tries, so defect) and defectBot are removed. Everything else is
-- unchanged.

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n a b = do
  r <- simulate a b
  case r of
    Nothing | n > 1 -> simRetry (n - 1) a b
    _ -> pure r

mirror :: Bot -> StrategyM Action
mirror opp = do
  m <- simRetry 2 opp inner
  case m of
    Just D -> pure D
    _ -> pure C

inner :: Bot
inner = bot mirror

submission :: Bot
submission = bot $ \opp -> do
  a1 <- mirror opp
  case a1 of
    D -> pure D
    C -> mirror opp
