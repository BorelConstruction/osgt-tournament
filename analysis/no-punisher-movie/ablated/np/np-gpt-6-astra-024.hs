module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-024 (variant field np): the sucker tests
-- are removed (at least 2 answers against defector, all C, so defect; more
-- than half C answers over both probes against defector, so defect, in
-- submission and judge), with the second probe against defector and the
-- other tests on those answers: the retaliation conditions on the early
-- cooperation (at least 2 answers against defector, all D), and in judge
-- the responsiveness test (cooperates with screened at least a third more
-- often, in shares of answers, than with defector), the conditions of the
-- mirror case (at least 2/3 D answers against defector, a larger share of C
-- with screened than with defector), the defection when screened got no
-- answer and the opponent had cooperated with defector (cn == 0 now always
-- cooperates) and the case of no answer against defector. screened, the
-- cheap version of the program that submission probes the opponent
-- against, loses its sucker test too (more than half C answers against
-- defector in 3 tries, so defect). The first probe against defector stays
-- for the early defection (no C against screened, none against defector),
-- a punish rule. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

defector :: Bot
defector = bot (\_ -> pure D)

reciprocal :: Int -> Bot
reciprocal n
  | n <= 0 = cooperator
  | otherwise = bot $ \opponent -> do
      result <- simulate opponent (reciprocal (n - 1))
      case result of
        Just a -> pure a
        Nothing -> pure C

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent probe
  | n <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent probe
      (cs, total) <- sample (n - 1) opponent probe
      case result of
        Nothing -> pure (cs, total)
        Just C -> pure (cs + 1, total + 1)
        Just D -> pure (cs, total + 1)

screened :: Bot
screened = bot $ \opponent -> do
  result <- simulate opponent (reciprocal 5)
  case result of
    Nothing -> pure C
    Just a -> pure a

judge :: Bot -> Int -> Int -> StrategyM Action
judge opponent cc cn
  | cn == 0 = pure C
  | 2 * cc >= cn = pure C
  | 3 * cc >= cn = do
      result <- simulate opponent submission
      case result of
        Nothing -> pure C
        Just a -> pure a
  | otherwise = pure D

submission :: Bot
submission = bot $ \opponent -> do
  (dc0, _) <- sample 3 opponent defector
  (cc0, cn0) <- sample 3 opponent screened
  if cn0 >= 2 && cc0 == cn0
    then pure C
    else if cn0 >= 2 && cc0 == 0 && dc0 == 0
      then pure D
      else do
        (cc1, cn1) <- sample 6 opponent screened
        judge opponent (cc0 + cc1) (cn0 + cn1)
