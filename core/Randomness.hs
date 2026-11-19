{-# LANGUAGE Safe #-}

module Randomness
  ( uniform
  ) where

import Strategy (Env (runUniformOperation), StrategyM (HiddenM))

-- | Return an integer greater than or equal to zero and less than
-- 'upperBound'. Every possible result has the same probability. The call uses
-- the random generator for the bot run in which it executes.
uniform :: Integer -> StrategyM Integer
uniform upperBound =
  HiddenM $ \environment ->
    runUniformOperation environment upperBound
