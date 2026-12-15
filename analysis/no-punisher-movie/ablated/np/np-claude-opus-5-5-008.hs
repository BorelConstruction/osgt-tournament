module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-008 (variant field np): the sucker test
-- (`isSucker`: 3 C answers in a row against defectBot, each with up to 3
-- tries, so defect) and defectBot are removed. Everything else is unchanged.

cooperateBot :: Bot
cooperateBot = bot (const (pure C))

maxDepth :: Int
maxDepth = 12

-- simulate, retrying up to n times while the result is Nothing
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n a b = do
  r <- simulate a b
  case r of
    Nothing | n > 1 -> simRetry (n - 1) a b
    _ -> pure r

-- terminal copy: do what the opponent does against CooperateBot
terminal :: Bot
terminal = bot $ \opp -> do
  r <- simRetry 2 opp cooperateBot
  pure (if r == Just D then D else C)

-- nested copy: a plain mirror with bounded depth
inner :: Int -> Bot
inner depth = bot $ \opp -> do
  let next = if depth + 1 >= maxDepth then terminal else inner (depth + 1)
  r <- simRetry 2 opp next
  pure (if r == Just D then D else C)

top :: Bot
top = bot $ \opp -> do
  r1 <- simRetry 2 opp (inner 1)
  if r1 == Just D
    then pure D
    else do
      r2 <- simRetry 2 opp (inner 1)
      pure (if r2 == Just D then D else C)

submission :: Bot
submission = top
