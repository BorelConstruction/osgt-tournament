module Match
  ( DepthMasterSeed
  , BotMasterSeed
  , TournamentSeeds (..)
  , MatchId (..)
  , parseDepthMasterSeedHex
  , parseBotMasterSeedHex
  , renderDepthMasterSeedHex
  , renderBotMasterSeedHex
  , MatchConfig (..)
  , MatchResult (..)
  , runMatch
  ) where

import BotRandomness (seedBotGenerator)
import Control.Exception (evaluate)
import Game (Action, payoff)
import Randomness (sampleGeometric, seedDepthGenerator)
import Simulation (runBot)
import Strategy (Bot)
import TournamentSeeds
  ( BotMasterSeed
  , BotPosition (BotA, BotB)
  , DepthMasterSeed
  , MatchId (..)
  , TournamentSeeds (..)
  , deriveBotSeed
  , deriveDepthSeed
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , renderBotMasterSeedHex
  , renderDepthMasterSeedHex
  )

-- | Settings that are public and may differ between matches. 'runMatch' takes
-- the secret tournament seeds separately, so 'MatchConfig' never contains
-- them.
data MatchConfig = MatchConfig
  { -- | The public ID chosen for this match before 'runMatch' starts.
    matchId :: !MatchId
  , -- | The exact probability that ends the geometric depth draw. It must be
    -- greater than zero and at most one.
    matchSimulationDepthStopProbability :: !Rational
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

-- | Use the match number and tournament seeds to calculate one seed for
-- choosing the maximum simulation depth and one seed for each bot. Run both
-- bots with the same maximum depth, then calculate their payoffs. If any code
-- throws an exception, 'runMatch' lets the caller receive it.
runMatch
  :: TournamentSeeds
  -> MatchConfig
  -> Bot
  -> Bot
  -> IO MatchResult
runMatch tournamentSeeds config botA botB = do
  sampledSimulationDepth <- evaluate sampledDepth
  (actionA, _) <-
    runBot
      sampledSimulationDepth
      (seedBotGenerator botSeedA)
      botA
      botB
  (actionB, _) <-
    runBot
      sampledSimulationDepth
      (seedBotGenerator botSeedB)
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
        (seedDepthGenerator depthSeed)
    depthSeed =
      deriveDepthSeed
        (tournamentDepthMasterSeed tournamentSeeds)
        (matchId config)
    botSeedA =
      deriveBotSeed
        (tournamentBotMasterSeed tournamentSeeds)
        (matchId config)
        BotA
    botSeedB =
      deriveBotSeed
        (tournamentBotMasterSeed tournamentSeeds)
        (matchId config)
        BotB
