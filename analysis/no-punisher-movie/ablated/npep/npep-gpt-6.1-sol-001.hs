module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-001 (variant field npep): the sucker
-- test (one C answer against defector, so defect) and defector are removed.
-- Everything else is unchanged.

predict :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
predict attempts target other = do
  answer <- simulate target other
  case answer of
    Nothing | attempts > 1 -> predict (attempts - 1) target other
    _ -> pure answer

mirror :: Maybe Action -> Action
mirror (Just D) = D
mirror _ = C

simpleReciprocal :: Bot
simpleReciprocal = bot $ \opponent -> do
  reply <- simulate opponent simpleReciprocal
  pure (mirror reply)

reciprocal :: Int -> Bot
reciprocal depth
  | depth <= 0 = simpleReciprocal
  | otherwise = bot $ \opponent -> do
      reply <- predict 3 opponent (reciprocal (depth - 1))
      pure (mirror reply)

submission :: Bot
submission = bot $ \opponent -> do
  reply <- predict 3 opponent (reciprocal 12)
  pure (mirror reply)
