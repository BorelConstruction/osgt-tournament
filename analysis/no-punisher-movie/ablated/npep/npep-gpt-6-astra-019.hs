module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-019 (variant field npep): the sucker test
-- (probe's first guard: 3 C answers against defector within 6 tries, so
-- defect) is removed. probe's 6 simulations against defector stay, because
-- checkFair's final rule still uses their D count; probe's C count is no
-- longer used. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> probe opponent 6 0 0

probe :: Bot -> Int -> Int -> Int -> StrategyM Action
probe opponent remaining cs ds
  | remaining <= 0 = checkFair opponent 2 0 ds
  | otherwise = do
      response <- simulate opponent defector
      case response of
        Just C -> probe opponent (remaining-1) (cs+1) ds
        Just D -> probe opponent (remaining-1) cs (ds+1)
        Nothing -> probe opponent (remaining-1) cs ds

checkFair :: Bot -> Int -> Int -> Int -> StrategyM Action
checkFair opponent remaining cs ds
  | remaining <= 0 = pure (if cs == 0 && ds >= 3 then D else C)
  | otherwise = do
      response <- simulate opponent fair
      case response of
        Just D -> pure D
        Just C -> checkFair opponent (remaining-1) (cs+1) ds
        Nothing -> checkFair opponent (remaining-1) cs ds

defector :: Bot
defector = bot (\_ -> pure D)

fair :: Bot
fair = bot $ \opponent -> do
  response <- simulate opponent fair
  pure $ case response of
    Just action -> action
    Nothing -> C
