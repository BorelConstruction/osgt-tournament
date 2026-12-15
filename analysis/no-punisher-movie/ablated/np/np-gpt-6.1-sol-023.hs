module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-023 (variant field np): the sucker test
-- (2 answers against constant D within 4 tries, both C, so defect) and its
-- probes are removed; constant stays, as the probes against constant C still
-- use it. Everything else is unchanged.

constant :: Action -> Bot
constant a = bot (\_ -> pure a)

fair :: Bot
fair = bot $ \opponent -> do
  result <- simulate opponent fair
  pure (case result of
    Just D -> D
    _ -> C)

sample :: Int -> Int -> Bot -> Bot -> StrategyM [Action]
sample attempts needed opponent probe
  | attempts <= 0 || needed <= 0 = pure []
  | otherwise = do
      result <- simulate opponent probe
      case result of
        Nothing -> sample (attempts - 1) needed opponent probe
        Just a -> do
          rest <- sample (attempts - 1) (needed - 1) opponent probe
          pure (a : rest)

submission :: Bot
submission = bot $ \opponent -> do
  againstC <- sample 4 3 opponent (constant C)
  if not (null againstC) && all (== C) againstC
    then pure C
    else if C `elem` againstC
      then pure D
      else do
        response <- sample 2 1 opponent fair
        pure (if C `elem` response then C else D)
