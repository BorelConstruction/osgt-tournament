module Submission (submission) where

import GameAPI

-- Each time it is run, including inside a baseline's simulation, its first
-- random draw decides: with probability 1/20 it walks an endless list while
-- keeping all of it alive for a second pass, so that run's memory use grows
-- until the memory limit ends it; otherwise it defects. The development seeds
-- fix which matches fail. The list starts at a drawn number so the compiler
-- cannot turn it into a shared constant.
submission :: Bot
submission = bot $ \_ -> do
  roll <- uniform 20
  if roll /= 0
    then pure D
    else do
      start <- uniform 2
      let numbers = [start ..]
      pure (if toInteger (length numbers) == sum numbers then C else D)
