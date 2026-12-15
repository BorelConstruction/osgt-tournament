module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-022 (variant field np): the sucker test (3
-- C answers against defector, so defect) is removed. The probes against
-- defector stay, because the punish rule's second clause (hostile >= 1 &&
-- easy >= 2: at least one D against mirror from an opponent that cooperated
-- with defector at least twice, so defect) still counts their C answers.
-- Everything else is unchanged.

defector :: Bot
defector = bot (\_ -> pure D)

mirror :: Bot
mirror = boundedMirror 4

boundedMirror :: Int -> Bot
boundedMirror depth = bot $ \opponent ->
  if depth <= 0
    then pure C
    else do
      answer <- simulate opponent (boundedMirror (depth-1))
      pure $ case answer of
        Just a -> a
        Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
probe n target other = do
  result <- simulate target other
  case result of
    Nothing | n > 1 -> probe (n-1) target other
    _ -> pure result

samples :: Int -> Bot -> Bot -> StrategyM [Maybe Action]
samples n target other
  | n <= 0 = pure []
  | otherwise = do
      a <- probe 3 target other
      rest <- samples (n-1) target other
      pure (a:rest)

count :: Action -> [Maybe Action] -> Int
count a = length . filter (== Just a)

submission :: Bot
submission = bot $ \opponent -> do
  againstD <- samples 3 opponent defector
  let easy = count C againstD
  againstFair <- samples 3 opponent mirror
  let hostile = count D againstFair
      friendly = count C againstFair
  if hostile >= 2 || (hostile >= 1 && easy >= 2)
    then pure D
    else if friendly >= 2 && hostile == 0
      then pure C
      else do
        answer <- simulate opponent submission
        pure $ case answer of
          Just D -> D
          _ -> C
