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
  , BotPosition (..)
  , BotSeed
  , sampleMatchDepth
  , matchBotSeed
  , runFinalBot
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
  , BotSeed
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
  sampledSimulationDepth <-
    evaluate (sampleMatchDepth tournamentSeeds config)
  actionA <-
    runFinalBot
      sampledSimulationDepth
      (matchBotSeed tournamentSeeds config BotA)
      botA
      botB
  actionB <-
    runFinalBot
      sampledSimulationDepth
      (matchBotSeed tournamentSeeds config BotB)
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

-- | Choose the match's maximum simulation depth from the depth master seed and
-- the public match ID. Both final bot runs of the match use this one value.
sampleMatchDepth :: TournamentSeeds -> MatchConfig -> Integer
sampleMatchDepth tournamentSeeds config =
  fst
    ( sampleGeometric
        (matchSimulationDepthStopProbability config)
        (seedDepthGenerator depthSeed)
    )
  where
    depthSeed =
      deriveDepthSeed
        (tournamentDepthMasterSeed tournamentSeeds)
        (matchId config)

-- | Calculate the secret seed of the bot that plays in the given position.
matchBotSeed :: TournamentSeeds -> MatchConfig -> BotPosition -> BotSeed
matchBotSeed tournamentSeeds config =
  deriveBotSeed
    (tournamentBotMasterSeed tournamentSeeds)
    (matchId config)

-- | Perform one of a match's two final bot runs: the acting bot chooses its
-- scored action against its opponent, using the match's sampled depth and the
-- seed of the acting bot's position. 'runMatch' performs both runs in one
-- process; the tournament performs each in its own child process, and both
-- paths call this function, so they produce the same actions. If bot code
-- throws an exception, the caller receives it.
runFinalBot :: Integer -> BotSeed -> Bot -> Bot -> IO Action
runFinalBot sampledSimulationDepth botSeed actingBot opponentBot = do
  (action, _) <-
    runBot
      sampledSimulationDepth
      (seedBotGenerator botSeed)
      actingBot
      opponentBot
  pure action
