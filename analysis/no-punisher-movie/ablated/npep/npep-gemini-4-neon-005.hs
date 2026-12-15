module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-005 (variant field npep): the sucker
-- test at depth 0 (two C answers against defectBot, so defect) and defectBot
-- are removed, so every depth mirrors. The counter copies botAt (d + 1) never
-- ran the test. Everything else is unchanged.

submission :: Bot
submission = botAt 0

botAt :: Int -> Bot
botAt d = bot $ \opponent -> mirror d opponent

mirror :: Int -> Bot -> StrategyM Action
mirror d opponent = do
  reply <- simulate opponent (botAt (d + 1))
  case reply of
    Just action -> pure action
    Nothing ->
      if d < 3
        then do
          retry <- simulate opponent (botAt (d + 1))
          case retry of
            Just action -> pure action
            Nothing -> pure C
        else pure C
