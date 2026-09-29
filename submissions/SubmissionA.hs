{-# LANGUAGE Safe #-}

module SubmissionA (submission) where

import GameAPI

-- | A submitted program is an ordinary compiled Haskell value. Constructing
-- it does not execute the strategy; the trusted match runner starts it later.
submission :: Bot
submission = bot $ \_ -> pure C
