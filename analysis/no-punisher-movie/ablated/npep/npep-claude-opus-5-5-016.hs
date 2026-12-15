module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-016 (variant field npep): the sucker
-- test (`exploit`: a C answer against defector, then a second probe that is
-- not D, so defect) and defector are removed. mirrorBot, the bot the
-- opponent is simulated against, has no such test and is unchanged.
-- Everything else is unchanged.

mirrorBot :: Bot
mirrorBot = bot $ \o -> do
  r <- simulate o mirrorBot
  pure (maybe C id r)

submission :: Bot
submission = bot $ \opp -> do
  a <- simulate opp mirrorBot
  b <- simulate opp mirrorBot
  if a == Just D || b == Just D then pure D else pure C
