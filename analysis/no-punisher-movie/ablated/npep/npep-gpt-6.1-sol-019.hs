module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-019 (variant field npep): the sucker
-- test (two C answers against alwaysD, each probe retried once after a
-- cut-off, so defect) and alwaysD are removed. Everything else is
-- unchanged.

observe :: Bot -> Bot -> StrategyM (Maybe Action)
observe target other = do
  first <- simulate target other
  case first of
    Nothing -> simulate target other
    _ -> pure first

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  case response of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> do
  response <- observe opponent reciprocal
  case response of
    Just D -> pure D
    _ -> pure C
