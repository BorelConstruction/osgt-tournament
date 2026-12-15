module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-017 (variant field npep): the sucker
-- test branch (screen's first result: 5 C answers against defector, so
-- defect) is removed from negotiator. screen and its probes against defector
-- stay, because its second result (any C answer against defector) still
-- decides whether reciprocate retries a cut-off simulation; its first result
-- is no longer used. negotiator also defines its counter copies (negotiator
-- (depth - 1)), so they lose the branch too. Everything else is unchanged.

defector :: Bot
defector = bot (\_ -> pure D)

screen :: Bot -> Int -> Int -> Int -> StrategyM (Bool, Bool)
screen opponent remaining cs ds
  | cs >= 5 = pure (True, True)
  | remaining <= 0 || ds >= 8 || (cs == 0 && ds >= 3) =
      pure (False, cs > 0)
  | otherwise = do
      result <- simulate opponent defector
      case result of
        Just C -> screen opponent (remaining - 1) (cs + 1) ds
        Just D -> screen opponent (remaining - 1) cs (ds + 1)
        Nothing -> screen opponent (remaining - 1) cs ds

reciprocate :: Bot -> Bot -> Bool -> StrategyM Action
reciprocate opponent counterfactual retry = do
  response <- simulate opponent counterfactual
  finalResponse <- case response of
    Nothing | retry -> simulate opponent counterfactual
    _ -> pure response
  pure $ case finalResponse of
    Just D -> D
    _ -> C

foundation :: Bot
foundation = bot $ \opponent -> do
  anchor <- uniform 32
  if anchor == 0
    then pure C
    else reciprocate opponent foundation True

negotiator :: Int -> Bot
negotiator depth
  | depth <= 0 = foundation
  | otherwise = bot $ \opponent -> do
      (_, sawCooperation) <- screen opponent 16 0 0
      reciprocate opponent (negotiator (depth - 1)) (not sawCooperation)

submission :: Bot
submission = negotiator 4
