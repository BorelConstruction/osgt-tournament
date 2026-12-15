module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-004 (variant field npep): the sucker tests
-- are removed from submission (`defensive`: up to 3 answers against alwaysD
-- in 7 tries, at least one and all C, so defect) and from its self-model
-- reference (`exploitable`: two C answers in a row against alwaysD, so
-- defect), together with alwaysD. Everything else is unchanged.

reference :: Int -> Bot
reference depth = bot $ \opponent ->
  if depth <= 0 then pure C else do
    first <- simulate opponent (reference (depth - 1))
    result <- case first of
      Nothing -> simulate opponent (reference (depth - 1))
      Just action -> pure (Just action)
    pure $ case result of
      Just action -> action
      Nothing -> C

samples :: Int -> Int -> Bot -> Bot -> StrategyM [Action]
samples attempts needed opponent proxy
  | attempts <= 0 || needed <= 0 = pure []
  | otherwise = do
      result <- simulate opponent proxy
      case result of
        Nothing -> samples (attempts - 1) needed opponent proxy
        Just action -> do
          rest <- samples (attempts - 1) (needed - 1) opponent proxy
          pure (action : rest)

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- samples 9 5 opponent (reference 8)
  let cs = length (filter (== C) friendly)
      ds = length (filter (== D) friendly)
  pure (if cs >= 2 && ds <= 1 && cs >= 3 * ds then C else D)
