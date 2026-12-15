module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-021 (variant field np): the sucker test
-- (`punishes`: unless the opponent defected against alwaysD in at least 4 of
-- 6 probes, defect) and alwaysD are removed, so submission goes straight to
-- the probes against alwaysC. Everything else is unchanged.

alwaysC :: Bot
alwaysC = bot (\_ -> pure C)

reference :: Bot
reference = bot $ \opponent -> do
  answer <- simulate opponent reference
  case answer of
    Nothing -> pure C
    Just a -> pure a

probe :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
probe n target other
  | n <= 0 = pure Nothing
  | otherwise = do
      result <- simulate target other
      case result of
        Nothing -> probe (n-1) target other
        Just a -> pure (Just a)

reciprocates :: Int -> Bot -> StrategyM Action
reciprocates n opponent
  | n <= 0 = pure D
  | otherwise = do
      answer <- probe 2 opponent reference
      if answer == Just C then pure C else reciprocates (n-1) opponent

submission :: Bot
submission = bot $ \opponent -> do
  c1 <- probe 3 opponent alwaysC
  c2 <- probe 3 opponent alwaysC
  c3 <- probe 3 opponent alwaysC
  let answers = [c1,c2,c3]
  if all (== Just C) answers
    then pure C
    else if length (filter (== Just D) answers) >= 2
      then reciprocates 3 opponent
      else pure D
