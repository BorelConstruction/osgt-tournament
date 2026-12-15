module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-002 (variant field np): the sucker test (no
-- D among the answers to 3 probes against alwaysD, also when all 3 were cut
-- off, so defect) is removed. The probes against alwaysD stay, because the
-- noisy rule counts their C answers. policy also defines the counter copy
-- (policy (depth - 1)), so the copy loses the test too. Everything else is
-- unchanged.

alwaysD :: Bot
alwaysD = bot (\_ -> pure D)

alwaysC :: Bot
alwaysC = bot (\_ -> pure C)

mirror :: Bot
mirror = bot $ \opponent -> retryMirror opponent 2

retryMirror :: Bot -> Int -> StrategyM Action
retryMirror opponent attempts
  | attempts <= 0 = pure C
  | otherwise = do
      result <- simulate opponent mirror
      case result of
        Just action -> pure action
        Nothing -> retryMirror opponent (attempts - 1)

submission :: Bot
submission = policy 2

policy :: Int -> Bot
policy depth = bot $ \opponent -> do
  againstD <- sample opponent alwaysD 3
  againstC <- sample opponent alwaysC 3
  let cooperative = not (null againstC) && all (== C) againstC
      mixed = C `elem` againstC && D `elem` againstC
      noisy = mixed && countC (againstD ++ againstC) >= 3
  if cooperative then pure C
  else if noisy then pure D
  else do
    let partner = if depth <= 0 then mirror else policy (depth - 1)
    confirm opponent partner 2

countC :: [Action] -> Int
countC actions = length (filter (== C) actions)

sample :: Bot -> Bot -> Int -> StrategyM [Action]
sample opponent partner attempts
  | attempts <= 0 = pure []
  | otherwise = do
      result <- simulate opponent partner
      rest <- sample opponent partner (attempts - 1)
      pure (case result of Nothing -> rest; Just action -> action : rest)

confirm :: Bot -> Bot -> Int -> StrategyM Action
confirm opponent partner attempts
  | attempts <= 0 = pure D
  | otherwise = do
      result <- simulate opponent partner
      case result of
        Just C -> pure C
        _ -> confirm opponent partner (attempts - 1)
