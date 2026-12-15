module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-002 (variant field npep): the
-- sucker test (5 probes against defectB, at least 2 C answers and C at least
-- 2/5 of the answers, so defect) is removed with its C count a. The probes,
-- sims and defectB stay, because the cut-off default uses their D count b
-- (if 3 simulations against submission are all cut off, defect if a probe
-- answered D). Everything else is unchanged.

defectB :: Bot
defectB = bot (\_ -> pure D)

sims :: Int -> Bot -> Bot -> StrategyM [Action]
sims 0 _ _ = pure []
sims n o b = do
  r <- simulate o b
  rest <- sims (n - 1) o b
  pure (case r of
           Just a -> a : rest
           Nothing -> rest)

firstAns :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
firstAns 0 _ _ = pure Nothing
firstAns n o b = do
  r <- simulate o b
  case r of
    Just a -> pure (Just a)
    Nothing -> firstAns (n - 1) o b

submission :: Bot
submission = bot $ \opp -> do
  rs <- sims 5 opp defectB
  let b = length (filter (== D) rs)
  r2 <- firstAns 3 opp submission
  case r2 of
    Just D -> pure D
    Just C -> pure C
    Nothing -> if b > 0 then pure D else pure C
