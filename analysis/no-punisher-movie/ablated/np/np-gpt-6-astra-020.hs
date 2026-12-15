module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-020 (variant field np): every test on the
-- opponent's answers against defector is removed, with that probe and
-- defector: the sucker test (at least 3 C answers against defector and no
-- D, so defect), the retaliation condition on the cooperator shortcut (at
-- least 2 D answers against defector), the responsiveness test improvedD
-- (cooperates with reciprocal at least 30 points more often than with
-- defector) and the requirement of at least 3 answers against defector.
-- improvedC (at least 25 points more often than with cooperator) does not
-- use defector and is kept. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  case answer of
    Just action -> pure action
    Nothing -> do
      retry <- simulate opponent reciprocal
      pure (case retry of
        Just action -> action
        Nothing -> C)

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample count opponent witness = go (2*count) count 0 0
  where
    go 0 _ c d = pure (c,d)
    go _ 0 c d = pure (c,d)
    go budget n c d = do
      answer <- simulate opponent witness
      case answer of
        Just C -> go (budget-1) (n-1) (c+1) d
        Just D -> go (budget-1) (n-1) c (d+1)
        Nothing -> go (budget-1) n c d

submission :: Bot
submission = bot $ \opponent -> do
  (cc,cd) <- sample 10 opponent cooperator
  if cc >= 3 && cc >= 9*cd
    then pure C
    else do
      (rc,rd) <- sample 10 opponent reciprocal
      let cn = cc+cd
          rn = rc+rd
          improvedC = 4*rc*cn >= (4*cc+cn)*rn
      pure (if rn >= 3 && cn >= 3
                && 5*rc >= 3*rn && improvedC
              then C else D)
