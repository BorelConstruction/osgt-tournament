{-# LANGUAGE Safe #-}

module Randomness
  ( DepthGenerator
  , seedDepthGenerator
  , sampleBernoulli
  , sampleGeometric
  , uniform
  ) where

import Data.Bits (shiftR, xor)
import Data.Ratio (denominator, numerator)
import Data.Word (Word64)
import Strategy (Env (runUniformOperation), StrategyM (HiddenM))
import UniformSampling (sampleUniformWith)

-- | Keeps track of the random values used to choose simulation depth. The same
-- initial seed always produces the same sequence of values.
newtype DepthGenerator = DepthGenerator Word64
  deriving (Eq)

seedDepthGenerator :: Word64 -> DepthGenerator
seedDepthGenerator = DepthGenerator

-- | Return an integer greater than or equal to zero and less than
-- 'upperBound'. Every possible result has the same probability. The call uses
-- the random generator for the bot run in which it executes.
uniform :: Integer -> StrategyM Integer
uniform upperBound =
  HiddenM $ \environment ->
    runUniformOperation environment upperBound

-- | Return 'True' with the given exact probability, without converting it to a
-- floating-point number. This function throws an error when the probability is
-- less than zero or greater than one.
sampleBernoulli :: Rational -> DepthGenerator -> (Bool, DepthGenerator)
sampleBernoulli probability generator
  | probability < 0 || probability > 1 =
      error "Bernoulli probability must be between 0 and 1"
  | successes == 0 = (False, generator)
  | successes == trials = (True, generator)
  | otherwise =
      let (draw, nextGenerator) =
            sampleUniformWith nextDepthWord trials generator
       in (draw < successes, nextGenerator)
  where
    successes = numerator probability
    trials = denominator probability

-- | Count failures before the first successful Bernoulli draw. This is the
-- geometric distribution on non-negative integers:
--
-- @P(depth = k) = stopProbability * (1 - stopProbability) ^ k@.
--
-- A zero stop probability would make this function run forever. Therefore,
-- this function rejects zero as well as values outside the range.
sampleGeometric
  :: Rational
  -> DepthGenerator
  -> (Integer, DepthGenerator)
sampleGeometric stopProbability generator
  | stopProbability <= 0 || stopProbability > 1 =
      error "geometric stop probability must be greater than zero and at most one"
  | otherwise = countFailures 0 generator
  where
    countFailures
      :: Integer
      -> DepthGenerator
      -> (Integer, DepthGenerator)
    countFailures depth currentGenerator =
      case sampleBernoulli stopProbability currentGenerator of
        (True, nextGenerator) -> (depth, nextGenerator)
        (False, nextGenerator) ->
          let nextDepth = depth + 1
           in nextDepth `seq` countFailures nextDepth nextGenerator

nextDepthWord :: DepthGenerator -> (Word64, DepthGenerator)
nextDepthWord (DepthGenerator state) =
  let nextState = state + 0x9e3779b97f4a7c15
      mixed1 = (nextState `xor` (nextState `shiftR` 30)) * 0xbf58476d1ce4e5b9
      mixed2 = (mixed1 `xor` (mixed1 `shiftR` 27)) * 0x94d049bb133111eb
      output = mixed2 `xor` (mixed2 `shiftR` 31)
   in output `seq` (output, DepthGenerator nextState)
