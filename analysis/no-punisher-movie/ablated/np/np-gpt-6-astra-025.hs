module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-025 (variant field np): classify's
-- exploitation tests are removed: the sucker test (some C and no D against
-- defector, so defect) and every condition on the answers against defector
-- in responsive and friendly (the opponent had to defect against defector
-- often enough, and cooperate with the other probe clearly more often than
-- with defector, to pass friendly or handshake's first test, responsive).
-- classify also defines the self-model provisional, so the self-model loses
-- the tests too. The probes against defector and defector are kept, because
-- handshake's exception for opponents that defect against cooperator
-- (dn >= 4 and 7 * dd >= 4 * dn) still uses them. Everything else is
-- unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

defector :: Bot
defector = bot (\_ -> pure D)

reciprocal :: Int -> Bot
reciprocal n
  | n <= 0 = cooperator
  | otherwise = bot $ \opponent -> do
      first <- simulate opponent (reciprocal (n - 1))
      case first of
        Just a -> pure a
        Nothing -> do
          second <- simulate opponent (reciprocal (n - 1))
          case second of
            Just a -> pure a
            Nothing -> pure C

sample :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts needed target partner
  | attempts <= 0 || needed <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate target partner
      case result of
        Nothing -> sample (attempts - 1) needed target partner
        Just a -> do
          (cs, ds) <- sample (attempts - 1) (needed - 1) target partner
          pure (cs + if a == C then 1 else 0, ds + if a == D then 1 else 0)

responsive :: (Int, Int) -> Bool
responsive (cc, cd) =
  let cn = cc + cd
  in cn >= 3 &&
     4 * cc >= 3 * cn

friendly :: (Int, Int) -> Bool
friendly c@(cc, cd) =
  let cn = cc + cd
  in responsive c ||
     (cn >= 5 && cd == 0) ||
     (cn >= 4 &&
      7 * cc >= 6 * cn)

handshake :: (Int, Int) -> (Int, Int) -> (Int, Int) -> Bool
handshake (dc, dd) (cc, cd) r@(rc, rd) =
  let dn = dc + dd
      cn = cc + cd
      rn = rc + rd
  in responsive r ||
     (dn >= 4 && cn >= 4 && rn >= 4 &&
      3 * cc <= cn && 7 * dd >= 4 * dn &&
      7 * rc >= 5 * rn)

classify :: Bot -> StrategyM Action
classify opponent = do
  d <- sample 14 9 opponent defector
  c <- sample 14 9 opponent cooperator
  if friendly c
    then pure C
    else do
      r <- sample 14 9 opponent (reciprocal 10)
      pure (if handshake d c r then C else D)

provisional :: Bot
provisional = bot classify

submission :: Bot
submission = bot $ \opponent -> do
  proposed <- classify opponent
  case proposed of
    D -> pure D
    C -> do
      (cs, ds) <- sample 5 3 opponent provisional
      pure (if cs >= 2 && cs > ds then C else D)
