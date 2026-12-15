module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-025 (variant field npep): both
-- exploitation tests are removed: the sucker test (3 C answers against
-- defector, so defect) and the temptation term 3 * (2 * dc + 1) in
-- preferCooperation (the gain T - P = 3, with the T = 4 the program was told,
-- times the estimated chance that the opponent cooperates while we defect,
-- taken from its answers against defector), so the program cooperates when
-- the estimated value of cooperating beats mutual defection. probeDefector
-- and defector, which only these tests used, are removed, with the arguments
-- dc and dn and the factors dn + 2, which cancel. Everything else is
-- unchanged.

reciprocator :: Bot
reciprocator = bot $ \opponent -> do
  answer <- simulate opponent reciprocator
  pure $ case answer of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> probePartner opponent 4 0 0

preferCooperation :: Int -> Int -> Bool
preferCooperation rc rn =
  4 * (rc + 2) >
    2 * (rn + 2)

probePartner :: Bot -> Int -> Int -> Int -> StrategyM Action
probePartner opponent attempts cs ns
  | preferCooperation cs 3 = pure C
  | not (preferCooperation (cs + 3 - ns) 3) = pure D
  | attempts <= 0 || ns >= 3 =
      pure (if preferCooperation cs ns then C else D)
  | otherwise = do
      answer <- simulate opponent reciprocator
      case answer of
        Nothing -> probePartner opponent (attempts - 1) cs ns
        Just C -> probePartner opponent (attempts - 1) (cs + 1) (ns + 1)
        Just D -> probePartner opponent (attempts - 1) cs (ns + 1)
