module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-021 (variant field npep): classify's
-- exploitation tests are removed, with the probes against defector that only
-- they used: the sucker test (fewer than 2 D answers against defector, or
-- fewer D than C, so defect) and the responsiveness test in both later
-- stages (contrast: the opponent cooperates with cooperator, or with
-- reciprocal, less than 40 points more often than with defector, so no C).
-- The probes' own cut-off rule (no answer against defector, so cooperate)
-- goes with them. contrast and defector are removed too. classify also
-- defines the self-model classifier, so the self-model loses the tests too.
-- Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot (mirror 2)
  where
    mirror :: Int -> Bot -> StrategyM Action
    mirror n opponent = do
      answer <- simulate opponent reciprocal
      case answer of
        Just action -> pure action
        Nothing -> if n > 1 then mirror (n - 1) opponent else pure C

sample :: Bot -> Bot -> Int -> Int -> Int -> Int -> StrategyM (Int, Int)
sample opponent probe attempts wanted cs ds
  | attempts <= 0 || cs + ds >= wanted = pure (cs, ds)
  | otherwise = do
      answer <- simulate opponent probe
      case answer of
        Just C -> sample opponent probe (attempts - 1) wanted (cs + 1) ds
        Just D -> sample opponent probe (attempts - 1) wanted cs (ds + 1)
        Nothing -> sample opponent probe (attempts - 1) wanted cs ds

classifier :: Bot
classifier = bot classify

classify :: Bot -> StrategyM Action
classify opponent = do
  (c1, d1) <- sample opponent cooperator 7 5 0 0
  if c1 >= 2 && c1 >= 4 * d1
    then pure C
    else do
      (c2, d2) <- sample opponent reciprocal 10 7 0 0
      pure (if c2 >= 2 && c2 >= 2 * d2 then C else D)

submission :: Bot
submission = bot $ \opponent -> do
  tentative <- classify opponent
  case tentative of
    D -> pure D
    C -> do
      answer <- simulate opponent classifier
      pure (if answer == Just D then D else C)
