module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-013 (variant field npep): the sucker
-- test (`probes`: 3 C answers in a row against alwaysD, at most 2 cut-offs
-- retried, so defect), probes and alwaysD are removed. player also defines
-- the counter copies player 1 and player 0, so the copies lose the test too.
-- Everything else is unchanged.

friendly :: Bot
friendly = bot $ \opponent -> do
  a <- simulate opponent friendly
  pure $ case a of
    Just x -> x
    Nothing -> C

submission :: Bot
submission = player 2

player :: Int -> Bot
player depth = bot $ \opponent -> do
  response <- retry 1 opponent friendly
  case response of
    Just D -> pure D
    _ -> do
      let model = if depth > 0 then player (depth - 1) else friendly
      answer <- retry 1 opponent model
      pure $ case answer of
        Just a -> a
        Nothing -> C

retry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
retry n opponent other = do
  a <- simulate opponent other
  case a of
    Nothing | n > 0 -> retry (n - 1) opponent other
    _ -> pure a
