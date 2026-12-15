module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-003 (variant field npep): the sucker
-- test (`exploitable`: 3 C answers against defector within 5 tries and no D,
-- so defect) and defector are removed, so play goes straight to mirror. play
-- also defines the self-model inner (play 1), so inner loses the test too.
-- Everything else is unchanged.

mirror :: Int -> Bot -> StrategyM Action
mirror tries opp
  | tries <= 0 = pure C
  | otherwise = do
      r <- simulate opp inner
      case r of
        Just a -> pure a
        Nothing -> mirror (tries - 1) opp

play :: Int -> Bot -> StrategyM Action
play tries opp = mirror tries opp

inner :: Bot
inner = bot (play 1)

submission :: Bot
submission = bot (play 3)
