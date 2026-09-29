module Match
  ( MatchConfig (..)
  , MatchResult (..)
  , runMatch
  ) where

import Control.Exception (evaluate)
import Data.Word (Word64)
import Game (Action, payoff)
import Randomness (seedGenerator)
import Simulation (runBot)
import Strategy (Bot)

-- | Trusted configuration for the two independent top-level executions that
-- make up a match.
data MatchConfig = MatchConfig
  { matchSimulationDepth :: !Int
  , matchSeedA :: !Word64
  , matchSeedB :: !Word64
  }
  deriving (Eq, Show)

-- | The actual actions and payoffs from a completed match. Simulated actions
-- observed while choosing these actions do not appear here and do not affect
-- the payoff directly.
data MatchResult = MatchResult
  { matchActionA :: !Action
  , matchActionB :: !Action
  , matchPayoffA :: !Int
  , matchPayoffB :: !Int
  }
  deriving (Eq, Show)

-- | Run each bot once against the other and score their two top-level actions.
-- Runtime failures deliberately propagate; the execution layer does not turn
-- failures into actions or scores.
runMatch :: MatchConfig -> Bot -> Bot -> IO MatchResult
runMatch config botA botB = do
  (actionA, _) <-
    runBot
      (matchSimulationDepth config)
      (seedGenerator (matchSeedA config))
      botA
      botB
  (actionB, _) <-
    runBot
      (matchSimulationDepth config)
      (seedGenerator (matchSeedB config))
      botB
      botA
  let (payoffA, payoffB) = payoff actionA actionB
  evaluatedPayoffA <- evaluate payoffA
  evaluatedPayoffB <- evaluate payoffB
  pure
    MatchResult
      { matchActionA = actionA
      , matchActionB = actionB
      , matchPayoffA = evaluatedPayoffA
      , matchPayoffB = evaluatedPayoffB
      }
