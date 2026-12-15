module Submission (submission) where

import GameAPI

-- RetryingFairBot (reference entrant, 2026-12-14): the epsilon-grounded
-- FairBot, except that a simulation that is cut off is tried again, up to
-- three attempts in all (the median number of attempts among the main
-- tournament's programs). It cooperates only if all three are cut off.
submission :: Bot
submission = bot (attempt 3)

attempt :: Int -> Bot -> StrategyM Action
attempt 0 _ = pure C
attempt n opponent = do
  answer <- simulate opponent submission
  case answer of
    Just action -> pure action
    Nothing -> attempt (n - 1) opponent
