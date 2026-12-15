module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-020 (variant field np): two exploitation
-- rules are removed. The first check loses its sucker test (at least 3
-- answers each against reciprocal and against defector, all C, so defect)
-- and keeps its rule against unconditional defectors (all D, so defect).
-- The responsiveness test loses its defector side: it required the
-- opponent's smoothed cooperation rate against reciprocal to exceed its rate
-- against defector by more than 1/4. The rate against defector and the 12
-- further probes against defector go, so the copy cooperates when
-- (cc + 1) / (nc + 2) > 1/4. The first 4 probes against defector stay for
-- the rule against defectors. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  result <- simulate opponent reciprocal
  pure (case result of
    Just D -> D
    _ -> C)

defector :: Bot
defector = bot (\_ -> pure D)

probe :: Int -> Bot -> Bot -> Integer -> Integer -> StrategyM (Integer, Integer)
probe n opponent model yes total
  | n <= 0 = pure (yes, total)
  | otherwise = do
      result <- simulate opponent model
      case result of
        Nothing -> probe (n - 1) opponent model yes total
        Just C -> probe (n - 1) opponent model (yes + 1) (total + 1)
        Just D -> probe (n - 1) opponent model yes (total + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (c0, n0) <- probe 4 opponent reciprocal 0 0
  (d0, m0) <- probe 4 opponent defector 0 0
  if n0 >= 3 && m0 >= 3 &&
     (c0 == 0 && d0 == 0)
    then pure D
    else do
      (cc, nc) <- probe 12 opponent reciprocal c0 n0
      let advantage = cc + 1
          scale = nc + 2
      pure (if 4 * advantage > scale then C else D)
