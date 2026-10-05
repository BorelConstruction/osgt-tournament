module SubmissionB (submission) where

import GameAPI

-- | Copy the opponent's simulated action, cooperating when the sampled
-- simulation-depth cap refuses the request.
submission :: Bot
submission =
  bot
    (\opponent -> do
      simulatedAction <- simulate opponent submission
      case simulatedAction of
        Nothing -> pure C
        Just action -> pure action
    )
