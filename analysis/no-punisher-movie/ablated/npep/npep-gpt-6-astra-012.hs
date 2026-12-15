module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-012 (variant field npep): the sucker test
-- (`exploitable`: 2 C answers against alwaysD within 5 probes, each retried
-- once after a cut-off, so defect) is removed from decision, together with
-- exploitable, probe, alwaysD and decision's argument that set the number of
-- probes (5 in submission, 2 in proxy). decision also defines the counter
-- copy proxy, so proxy loses the test too. Everything else is unchanged.

alwaysC :: Bot
alwaysC = bot (const (pure C))

hope :: Int -> Bot -> Bot -> StrategyM Action
hope remaining target other
  | remaining <= 0 = pure D
  | otherwise = do
      result <- simulate target other
      case result of
        Just C -> pure C
        _ -> hope (remaining - 1) target other

submission :: Bot
submission = decision (proxy 3)

decision :: Bot -> Bot
decision partner = bot $ \opponent -> hope 3 opponent partner

proxy :: Int -> Bot
proxy depth
  | depth <= 0 = alwaysC
  | otherwise = decision (proxy (depth - 1))
