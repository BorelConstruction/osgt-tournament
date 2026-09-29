{-# LANGUAGE Safe #-}

module SubmissionB (submission) where

import GameAPI

-- | Copy the opponent's simulated action, cooperating when the configured
-- simulation depth refuses the request.
submission :: Bot
submission = bot $ \opponent -> do
  simulatedAction <- simulate opponent submission
  case simulatedAction of
    Nothing -> pure C
    Just action -> pure action
