module Submission (submission) where

import GameAPI

-- Copy what the opponent does against this bot; cooperate at the depth limit.
submission :: Bot
submission =
  bot
    ( \opponent -> do
        observed <- simulate opponent submission
        pure (maybe C id observed)
    )
