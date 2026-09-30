module Match
  ( MatchConfig (..)
  , MatchResult (..)
  , runMatch
  ) where

import Control.Exception (evaluate)
import Data.Word (Word64)
import Game (Action, payoff)
import Randomness (sampleGeometric, seedGenerator)
import Simulation (runBot)
import Strategy (Bot)

-- | Trusted configuration for the shared simulation-depth draw and the two
-- independent top-level executions that make up a match.
data MatchConfig = MatchConfig
  { -- | The exact probability that ends the geometric depth draw. It must be
    -- greater than zero and at most one.
    matchSimulationDepthStopProbability :: !Rational
  , -- | A dedicated seed for the depth draw. Strategy randomness never
    -- consumes this stream.
    matchSimulationDepthSeed :: !Word64
  , matchSeedA :: !Word64
  , matchSeedB :: !Word64
  }
  deriving (Eq, Show)

-- | The sampled depth, actual actions, and payoffs from a completed match.
-- Simulated actions observed while choosing these actions do not appear here
-- and do not affect the payoff directly.
data MatchResult = MatchResult
  { matchSampledSimulationDepth :: !Integer
  , matchActionA :: !Action
  , matchActionB :: !Action
  , matchPayoffA :: !Int
  , matchPayoffB :: !Int
  }
  deriving (Eq, Show)

-- | Sample one geometric maximum nesting depth, run each bot once against the
-- other with that shared depth, and score their two top-level actions. Runtime
-- failures deliberately propagate; the execution layer does not turn failures
-- into actions or scores.
runMatch :: MatchConfig -> Bot -> Bot -> IO MatchResult
runMatch config botA botB = do
  sampledSimulationDepth <- evaluate sampledDepth
  (actionA, _) <-
    runBot
      sampledSimulationDepth
      (seedGenerator (matchSeedA config))
      botA
      botB
  (actionB, _) <-
    runBot
      sampledSimulationDepth
      (seedGenerator (matchSeedB config))
      botB
      botA
  let (payoffA, payoffB) = payoff actionA actionB
  evaluatedPayoffA <- evaluate payoffA
  evaluatedPayoffB <- evaluate payoffB
  pure
    MatchResult
      { matchSampledSimulationDepth = sampledSimulationDepth
      , matchActionA = actionA
      , matchActionB = actionB
      , matchPayoffA = evaluatedPayoffA
      , matchPayoffB = evaluatedPayoffB
      }
  where
    (sampledDepth, _) =
      sampleGeometric
        (matchSimulationDepthStopProbability config)
        (seedGenerator (matchSimulationDepthSeed config))
