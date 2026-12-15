module Submission (submission) where

import GameAPI

-- The development baseline FairBot as an entrant: simulate the opponent
-- against this bot once, copy the answer, and cooperate when the simulation
-- stops. No retries, no depth counter, no tests.
submission :: Bot
submission = bot $ \opponent -> do
  answer <- simulate opponent submission
  pure (maybe C id answer)
