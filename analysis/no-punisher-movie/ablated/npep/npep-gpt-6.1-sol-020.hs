module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-020 (variant field npep): the sucker
-- test (at least 3 C and no D in 5 probes against defector, so defect) is
-- removed. The 5 probes against defector stay, because the `unreliable`
-- rule (mixed answers against defector and against cooperator, so defect)
-- uses them. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> do
  (cs, ds) <- survey 5 opponent defector
  unreliable <- if cs > 0 && ds > 0
    then do
      (cc, cd) <- survey 4 opponent cooperator
      pure (cc > 0 && cd > 0)
    else pure False
  if unreliable then pure D else do
    response <- simulate opponent submission
    case response of
      Just action -> pure action
      Nothing -> do
        fallback <- simulate opponent witness
        pure $ case fallback of
          Just D -> D
          _ -> C

witness :: Bot
witness = bot $ \opponent -> do
  response <- simulate opponent witness
  pure $ case response of
    Just action -> action
    Nothing -> C

cooperator :: Bot
cooperator = bot (\_ -> pure C)

defector :: Bot
defector = bot (\_ -> pure D)

survey :: Int -> Bot -> Bot -> StrategyM (Int, Int)
survey n target other
  | n <= 0 = pure (0, 0)
  | otherwise = do
      response <- simulate target other
      (cs, ds) <- survey (n - 1) target other
      pure $ case response of
        Just C -> (cs + 1, ds)
        Just D -> (cs, ds + 1)
        Nothing -> (cs, ds)
