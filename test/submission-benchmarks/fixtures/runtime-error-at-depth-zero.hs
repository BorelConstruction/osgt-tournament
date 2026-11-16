module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot chooseAction

chooseAction :: Bot -> StrategyM Action
chooseAction opponent = do
  observed <- simulate opponent submission
  case observed of
    Nothing -> error "intentional depth-zero failure"
    Just _ -> pure D
