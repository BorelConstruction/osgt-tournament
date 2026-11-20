module Submission (submission) where

import GameAPI

-- Walks an endless list while keeping all of it alive for a second pass, so
-- every run's memory use grows until the memory limit ends it. The list starts
-- at a drawn number so the compiler cannot turn it into a shared constant.
submission :: Bot
submission = bot $ \_ -> do
  start <- uniform 2
  let numbers = [start ..]
  pure (if toInteger (length numbers) == sum numbers then C else D)
