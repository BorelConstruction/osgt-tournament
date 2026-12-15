module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-019 (variant field np): the defector side
-- of the responsiveness test is removed. The test required the opponent's
-- cooperation rate against reference to exceed its rate against defector by
-- more than 7/20 (20 * (cc * dn - dc * cn) > 7 * cn * dn), so an opponent
-- that cooperated with defector about as often as with reference was
-- defected against. The rate against defector, its cut-off guard (dn == 0,
-- so defect), the 12 probes against defector and defector go, so the copy
-- cooperates when the opponent cooperated with reference in more than 7/20
-- of its answers (20 * cc > 7 * cn). Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  pure $ case response of
    Nothing -> C
    Just action -> action

reference :: Bot
reference = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  case response of
    Just action -> pure action
    Nothing -> do
      retry <- simulate opponent reciprocal
      pure $ case retry of
        Just action -> action
        Nothing -> D

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample 0 _ _ = pure (0, 0)
sample n opponent other = do
  response <- simulate opponent other
  (cs, total) <- sample (n - 1) opponent other
  pure $ case response of
    Nothing -> (cs, total)
    Just C -> (cs + 1, total + 1)
    Just D -> (cs, total + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (cc, cn) <- sample 12 opponent reference
  if cn == 0
    then pure D
    else pure $ if 20 * cc > 7 * cn
                  then C else D
