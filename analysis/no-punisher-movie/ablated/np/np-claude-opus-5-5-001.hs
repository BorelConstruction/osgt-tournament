module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-001 (variant field np): the sucker test
-- (`naiveCheck`: 4 probes against defector, no D and at least 2 C, so
-- defect), defector and probes are removed. mkBot also defines the counter
-- copy (mkBot (d + 1)), so the copy loses the test too. Everything else is
-- unchanged.

submission :: Bot
submission = mkBot 0

maxDepth :: Int
maxDepth = 30

mkBot :: Int -> Bot
mkBot d = bot $ \opp ->
  if d >= maxDepth
    then pure C
    else do
      m <- simulate opp (mkBot (d + 1))
      case m of
        Just a -> pure a
        Nothing -> do
          m2 <- simulate opp (mkBot (d + 1))
          case m2 of
            Just a -> pure a
            Nothing -> pure C
