module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-001 (variant field np): the sucker
-- test (at least 2 C and no D in 3 probes against defectB, so defect) is
-- removed. Its probes stay, since the next rule (at least one C against
-- defectB and at least one D against coopB, so defect) and the cut-off
-- default use them. Everything else is unchanged.

defectB :: Bot
defectB = bot (\_ -> pure D)

coopB :: Bot
coopB = bot (\_ -> pure C)

tryN :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
tryN n act
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- act
      case r of
        Just a -> pure (Just a)
        Nothing -> tryN (n - 1) act

submission :: Bot
submission = bot $ \opp -> do
  r1 <- simulate opp defectB
  r2 <- simulate opp defectB
  r3 <- simulate opp defectB
  q1 <- simulate opp coopB
  q2 <- simulate opp coopB
  q3 <- simulate opp coopB
  let rs = [r1, r2, r3]
      cs = length (filter (== Just C) rs)
      ds = length (filter (== Just D) rs)
      qd = length (filter (== Just D) [q1, q2, q3])
  if cs >= 1 && qd >= 1
      then pure D
      else do
        s <- tryN 3 (simulate opp submission)
        case s of
          Just D -> pure D
          Just C -> pure C
          Nothing -> if ds >= 1 then pure D else pure C
