{-# LANGUAGE Safe #-}

module UniformSampling
  ( sampleUniformWith
  , sampleBernoulliWith
  ) where

import Data.Ratio (denominator, numerator)
import Data.Word (Word64)

-- | Return every integer from zero through @upperBound - 1@ with equal
-- probability. The function discards some generated values when using a
-- remainder directly would make smaller results more likely. When
-- @upperBound@ is one, it returns zero without using a random value.
sampleUniformWith
  :: (generator -> (Word64, generator))
  -> Integer
  -> generator
  -> (Integer, generator)
sampleUniformWith nextWord upperBound generator
  | upperBound <= 0 = error "uniform requires an upper bound greater than zero"
  | upperBound == 1 = (0, generator)
  | otherwise = sampleUntilAccepted generator
  where
    (wordCount, sampleSpace) = samplingSpace upperBound
    acceptedSpace = sampleSpace - sampleSpace `mod` upperBound

    sampleUntilAccepted currentGenerator =
      case drawWords nextWord wordCount currentGenerator of
        (candidate, nextGenerator)
          | candidate < acceptedSpace ->
              (candidate `mod` upperBound, nextGenerator)
          | otherwise -> sampleUntilAccepted nextGenerator

-- | Return 'True' with the given exact probability, without converting it to
-- a floating-point number: draw a uniform integer below the probability's
-- denominator and compare it with the numerator. Probabilities zero and one
-- use no random value. The function throws an error when the probability is
-- less than zero or greater than one.
sampleBernoulliWith
  :: (generator -> (Word64, generator))
  -> Rational
  -> generator
  -> (Bool, generator)
sampleBernoulliWith nextWord probability generator
  | probability < 0 || probability > 1 =
      error "Bernoulli probability must be between 0 and 1"
  | successes == 0 = (False, generator)
  | successes == trials = (True, generator)
  | otherwise =
      let (draw, nextGenerator) = sampleUniformWith nextWord trials generator
       in (draw < successes, nextGenerator)
  where
    successes = numerator probability
    trials = denominator probability

-- Find the smallest power of 2^64 that covers the requested range.
samplingSpace :: Integer -> (Int, Integer)
samplingSpace upperBound = go 0 1
  where
    go wordCount space
      | space >= upperBound = (wordCount, space)
      | otherwise = go (wordCount + 1) (space * wordBase)

drawWords
  :: (generator -> (Word64, generator))
  -> Int
  -> generator
  -> (Integer, generator)
drawWords nextWord wordCount generator = go wordCount 0 generator
  where
    go 0 value currentGenerator = (value, currentGenerator)
    go remaining value currentGenerator =
      case nextWord currentGenerator of
        (word, nextGenerator) ->
          let nextValue = value * wordBase + fromIntegral word
           in nextValue `seq` go (remaining - 1) nextValue nextGenerator

wordBase :: Integer
wordBase = 18446744073709551616
