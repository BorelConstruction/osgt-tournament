{-# LANGUAGE Safe #-}

module Randomness
  ( Generator
  , seedGenerator
  , sampleBernoulli
  , sampleGeometric
  , coin
  ) where

import Data.Bits (shiftR, xor)
import Data.Ratio (denominator, numerator)
import Data.Word (Word64)
import Strategy (Env (runCoinOperation), StrategyM (HiddenM))

-- | Runner-owned state for a stable SplitMix64 stream.
newtype Generator = Generator Word64
  deriving (Eq, Show)

seedGenerator :: Word64 -> Generator
seedGenerator = Generator

-- | Draw from the runtime-owned random stream when this computation executes.
-- Constructing or capturing the operation does not capture an execution
-- context.
coin :: Rational -> StrategyM Bool
coin probability =
  HiddenM $ \environment ->
    runCoinOperation environment probability

-- | Sample a Bernoulli distribution without converting the probability to a
-- floating-point number. Probabilities outside @[0, 1]@ are runner errors.
sampleBernoulli :: Rational -> Generator -> (Bool, Generator)
sampleBernoulli probability generator
  | probability < 0 || probability > 1 =
      error "Bernoulli probability must be between 0 and 1"
  | successes == 0 = (False, generator)
  | successes == trials = (True, generator)
  | otherwise =
      let (draw, nextGenerator) = uniformBelow trials generator
       in (draw < successes, nextGenerator)
  where
    successes = numerator probability
    trials = denominator probability

-- | Count failures before the first successful Bernoulli draw. This is the
-- geometric distribution on non-negative integers:
--
-- @P(depth = k) = stopProbability * (1 - stopProbability) ^ k@.
--
-- A zero stop probability would never terminate, so geometric parameters are
-- deliberately validated more strictly than ordinary Bernoulli probabilities.
sampleGeometric :: Rational -> Generator -> (Integer, Generator)
sampleGeometric stopProbability generator
  | stopProbability <= 0 || stopProbability > 1 =
      error "geometric stop probability must be greater than zero and at most one"
  | otherwise = countFailures 0 generator
  where
    countFailures :: Integer -> Generator -> (Integer, Generator)
    countFailures depth currentGenerator =
      case sampleBernoulli stopProbability currentGenerator of
        (True, nextGenerator) -> (depth, nextGenerator)
        (False, nextGenerator) ->
          let nextDepth = depth + 1
           in nextDepth `seq` countFailures nextDepth nextGenerator

-- | Uniformly sample @[0, upperBound)@. Rejection of the incomplete top
-- interval avoids the modulo bias that would otherwise change the Rational
-- probability.
uniformBelow :: Integer -> Generator -> (Integer, Generator)
uniformBelow upperBound generator
  | upperBound <= 0 = error "uniform upper bound must be positive"
  | upperBound == 1 = (0, generator)
  | otherwise = sampleUntilAccepted generator
  where
    (wordCount, sampleSpace) = samplingSpace upperBound
    acceptedSpace = sampleSpace - sampleSpace `mod` upperBound

    sampleUntilAccepted currentGenerator =
      case drawWords wordCount currentGenerator of
        (candidate, nextGenerator)
          | candidate < acceptedSpace ->
              (candidate `mod` upperBound, nextGenerator)
          | otherwise -> sampleUntilAccepted nextGenerator

-- Find the smallest power of 2^64 that covers the requested range.
samplingSpace :: Integer -> (Int, Integer)
samplingSpace upperBound = go 0 1
  where
    go wordCount space
      | space >= upperBound = (wordCount, space)
      | otherwise = go (wordCount + 1) (space * wordBase)

drawWords :: Int -> Generator -> (Integer, Generator)
drawWords wordCount generator = go wordCount 0 generator
  where
    go 0 value currentGenerator = (value, currentGenerator)
    go remaining value currentGenerator =
      case nextWord64 currentGenerator of
        (word, nextGenerator) ->
          let nextValue = value * wordBase + fromIntegral word
           in nextValue `seq` go (remaining - 1) nextValue nextGenerator

wordBase :: Integer
wordBase = 18446744073709551616

nextWord64 :: Generator -> (Word64, Generator)
nextWord64 (Generator state) =
  let nextState = state + 0x9e3779b97f4a7c15
      mixed1 = (nextState `xor` (nextState `shiftR` 30)) * 0xbf58476d1ce4e5b9
      mixed2 = (mixed1 `xor` (mixed1 `shiftR` 27)) * 0x94d049bb133111eb
      output = mixed2 `xor` (mixed2 `shiftR` 31)
   in output `seq` (output, Generator nextState)
