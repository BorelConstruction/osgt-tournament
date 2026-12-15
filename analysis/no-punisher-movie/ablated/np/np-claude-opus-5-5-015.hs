module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-015 (variant field np): the sucker test
-- (`naive`: 3 C answers against dBot within 8 tries at depth 0 and 5 deeper,
-- and no D, so defect) and dBot are removed. mkBot also defines the counter
-- copies (mkBot 1, mkBot (d + 1)), so the copies lose the test too.
-- Everything else is unchanged.

submission :: Bot
submission = mkBot 0

maxDepth :: Int
maxDepth = 25

mkBot :: Int -> Bot
mkBot d = bot $ \opp ->
  if d >= maxDepth
    then pure C
    else
      if d == 0
        then do
          r1 <- mirror 3 opp (mkBot 1)
          case r1 of
            Just D -> pure D
            _ -> do
              r2 <- mirror 2 opp (mkBot 1)
              case r2 of
                Just D -> pure D
                _ -> pure C
        else do
          r <- mirror 1 opp (mkBot (d + 1))
          case r of
            Just a -> pure a
            Nothing -> pure C

mirror :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
mirror n opp me
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate opp me
      case r of
        Just a -> pure (Just a)
        Nothing -> mirror (n - 1) opp me
