module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-015 (variant field npep): policy's two
-- exploitation tests are removed: the sucker test (at least 3 answers
-- against alwaysD, at least 2/3 of them C, so defect) and the temptation term
-- 3 * (2 * dc + 1) of defectionValue (the gain T - P = 3, with the T = 4 the
-- program was told, times the estimated chance that the opponent cooperates
-- while we defect, taken from its answers against alwaysD), so policy
-- cooperates when the estimated value of cooperating beats mutual defection.
-- The probes against alwaysD, which only these used (with the guard dn >= 2
-- and the factors dn + 2, which cancel), and alwaysD are removed. policy also
-- defines the self-model candidate, so the self-model loses both tests too.
-- Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  first <- simulate opponent reciprocal
  case first of
    Just action -> pure action
    Nothing -> do
      second <- simulate opponent reciprocal
      pure $ case second of
        Just action -> action
        Nothing -> C

sample :: Integer -> Bot -> Bot -> Integer -> Integer -> StrategyM (Integer, Integer)
sample remaining opponent probe successes total
  | remaining <= 0 = pure (successes, total)
  | otherwise = do
      answer <- simulate opponent probe
      case answer of
        Nothing -> sample (remaining - 1) opponent probe successes total
        Just C -> sample (remaining - 1) opponent probe (successes + 1) (total + 1)
        Just D -> sample (remaining - 1) opponent probe successes (total + 1)

policy :: Bot -> StrategyM Action
policy opponent = do
  (cc, cn) <- sample 10 opponent reciprocal 0 0
  let cooperationValue = 4 * (cc + 1)
      defectionValue = 2 * (cn + 2)
  pure $ if cn >= 2 && cooperationValue > defectionValue
    then C
    else D

candidate :: Bot
candidate = bot policy

submission :: Bot
submission = bot $ \opponent -> do
  proposed <- policy opponent
  case proposed of
    D -> pure D
    C -> do
      (cooperations, observed) <- sample 3 opponent candidate 0 0
      pure $ if cooperations == 0 && observed >= 2 then D else C
