module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-008 (variant field np): the sucker test
-- in play (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed, so play goes straight to mirror. play
-- also defines the counter copy (bot (play retries)) that mirror simulates
-- the opponent against, so the copy loses the test too. Everything else is
-- unchanged.

submission :: Bot
submission = bot (play 2)

play :: Int -> Bot -> StrategyM Action
play retries opponent = mirror retries opponent

mirror :: Int -> Bot -> StrategyM Action
mirror retries opponent = do
  reply <- simulate opponent (bot (play retries))
  case reply of
    Just D -> pure D
    Just C -> pure C
    Nothing ->
      if retries > 0
        then mirror (retries - 1) opponent
        else pure C
