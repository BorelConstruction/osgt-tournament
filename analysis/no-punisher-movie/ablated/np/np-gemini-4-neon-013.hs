module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-013 (variant field np): the sucker test
-- (`checkExploitable`: two C answers against defectBot within 3 tries and no
-- D, so defect), its k == 2 guard, checkExploitable with its comment and
-- defectBot are removed, so botWithRetries goes straight to mirror. Only the
-- top level (k == 2) ran the test; the counter copies that mirror simulates
-- the opponent against (botWithRetries 1 and 0) never did, so they behave as
-- before. Everything else is unchanged.

submission :: Bot
submission = botWithRetries 2

botWithRetries :: Int -> Bot
botWithRetries k = bot $ \opponent -> mirror k opponent

mirror :: Int -> Bot -> StrategyM Action
mirror k opponent = do
  let nextSelf = botWithRetries (if k > 0 then k - 1 else 0)
  res <- simulate opponent nextSelf
  case res of
    Just action -> pure action
    Nothing ->
      if k > 0
        then do
          res2 <- simulate opponent nextSelf
          case res2 of
            Just action -> pure action
            Nothing -> pure C
        else pure C
