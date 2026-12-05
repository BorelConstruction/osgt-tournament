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
  , runMatchWith
  , BotPosition (..)
  , BotSeed
  , StopSeed
  , FinalRunSetup (..)
  , finalRunSetup
  , MatchKey (..)
  , TournamentSeeding (..)
  , TournamentMatchConfig (..)
  , tournamentRunSetup
  , FinalRunResult (..)
  , SimulateCallLimitExceeded (..)
  , runFinalBot
  ) where

import BotRandomness
  ( StopGenerator
  , drawStop
  , seedBotGenerator
  , seedStopGenerator
  )
import Control.Exception (evaluate)
import Control.Monad (unless)
import Data.List (unfoldr)
import Game (Action, payoff)
import Simulation
  ( BotRunResult (botRunAction, botRunSimulateCalls)
  , SimulateCallLimitExceeded (..)
  , StopDecisions (StopDecisions)
  , runBot
  )
import Strategy (Bot)
import TournamentSeeds
  ( BotMasterSeed
  , BotPosition (BotA, BotB)
  , BotSeed
  , DepthMasterSeed
  , MatchId (..)
  , MatchKey (..)
  , StopSeed
  , TournamentSeeding (..)
  , TournamentSeeds (..)
  , deriveBotSeed
  , deriveStopSeed
  , deriveTournamentBotSeed
  , deriveTournamentStopSeed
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
  , -- | The exact probability that any one simulate call stops and returns
    -- 'Nothing'. It must be greater than zero and at most one.
    matchSimulationDepthStopProbability :: !Rational
  , -- | The most simulate calls that each final bot run of the match may
    -- make, counting calls at every nesting level and calls that stop. It
    -- must be at least one.
    matchSimulateCallLimit :: !Int
  }
  deriving (Eq, Show)

-- | The actual actions and payoffs from a completed match, and how many
-- simulate calls each final bot run made. Simulated actions observed while
-- choosing these actions do not appear here and do not affect the payoff
-- directly.
data MatchResult = MatchResult
  { matchActionA :: !Action
  , matchActionB :: !Action
  , matchPayoffA :: !Int
  , matchPayoffB :: !Int
  , matchSimulateCallsA :: !Int
  , matchSimulateCallsB :: !Int
  }
  deriving (Eq, Show)

-- | Derive each position's run setup from the match ID and the tournament
-- seeds, run both bots, then calculate their payoffs. If any code throws an
-- exception, including 'SimulateCallLimitExceeded', 'runMatch' lets the
-- caller receive it.
runMatch
  :: TournamentSeeds
  -> MatchConfig
  -> Bot
  -> Bot
  -> IO MatchResult
runMatch tournamentSeeds config = runMatchWith (finalRunSetup tournamentSeeds config)

-- | Run both bots, each with the setup that @setupFor@ gives its position,
-- then calculate their payoffs. 'runMatch' passes the setups of a numbered
-- match; a tournament match takes them from 'tournamentRunSetup'.
runMatchWith :: (BotPosition -> FinalRunSetup) -> Bot -> Bot -> IO MatchResult
runMatchWith setupFor botA botB = do
  resultA <- runFinalBot (setupFor BotA) botA botB
  resultB <- runFinalBot (setupFor BotB) botB botA
  let (payoffA, payoffB) =
        payoff (finalRunAction resultA) (finalRunAction resultB)
  evaluatedPayoffA <- evaluate payoffA
  evaluatedPayoffB <- evaluate payoffB
  pure
    MatchResult
      { matchActionA = finalRunAction resultA
      , matchActionB = finalRunAction resultB
      , matchPayoffA = evaluatedPayoffA
      , matchPayoffB = evaluatedPayoffB
      , matchSimulateCallsA = finalRunSimulateCalls resultA
      , matchSimulateCallsB = finalRunSimulateCalls resultB
      }

-- | Everything one final bot run needs besides its two bots: the probability
-- that each of its simulate calls stops, the most simulate calls it may make,
-- and the secret seeds of its two random streams. The tournament parent
-- derives it and sends it to the child process that performs the run.
data FinalRunSetup = FinalRunSetup
  { setupStopProbability :: !Rational
  , setupSimulateCallLimit :: !Int
  , setupStopSeed :: !StopSeed
  , setupBotSeed :: !BotSeed
  }

-- | Derive the setup of the final bot run in the given position from the
-- tournament seeds and the public match ID. The two positions get different
-- seeds, so their runs stop and draw random values independently.
finalRunSetup :: TournamentSeeds -> MatchConfig -> BotPosition -> FinalRunSetup
finalRunSetup tournamentSeeds config position =
  FinalRunSetup
    { setupStopProbability = matchSimulationDepthStopProbability config
    , setupSimulateCallLimit = matchSimulateCallLimit config
    , setupStopSeed =
        deriveStopSeed
          (tournamentDepthMasterSeed tournamentSeeds)
          (matchId config)
          position
    , setupBotSeed =
        deriveBotSeed
          (tournamentBotMasterSeed tournamentSeeds)
          (matchId config)
          position
    }

-- | Public settings of one tournament match. Unlike a 'MatchConfig', it names
-- the match by its key, from which 'tournamentRunSetup' derives the seeds, so
-- a match's random values do not depend on its place in the match list.
data TournamentMatchConfig = TournamentMatchConfig
  { tournamentMatchKey :: !MatchKey
  , tournamentMatchSeeding :: !TournamentSeeding
  , -- | As 'matchSimulationDepthStopProbability'.
    tournamentMatchStopProbability :: !Rational
  , -- | As 'matchSimulateCallLimit'.
    tournamentMatchSimulateCallLimit :: !Int
  }
  deriving (Eq, Show)

-- | Derive the setup of the final bot run in the given position of a
-- tournament match from the tournament seeds and the match's key. With
-- independent seeds the two positions get different seeds; with shared seeds
-- every run of the repetition gets the same ones.
tournamentRunSetup
  :: TournamentSeeds -> TournamentMatchConfig -> BotPosition -> FinalRunSetup
tournamentRunSetup tournamentSeeds config position =
  FinalRunSetup
    { setupStopProbability = tournamentMatchStopProbability config
    , setupSimulateCallLimit = tournamentMatchSimulateCallLimit config
    , setupStopSeed =
        deriveTournamentStopSeed
          seeding
          (tournamentDepthMasterSeed tournamentSeeds)
          key
          position
    , setupBotSeed =
        deriveTournamentBotSeed
          seeding
          (tournamentBotMasterSeed tournamentSeeds)
          key
          position
    }
  where
    seeding = tournamentMatchSeeding config
    key = tournamentMatchKey config

-- | What one final bot run produced: its action and its number of simulate
-- calls at every nesting level, including calls that stopped.
data FinalRunResult = FinalRunResult
  { finalRunAction :: !Action
  , finalRunSimulateCalls :: !Int
  }
  deriving (Eq, Show)

-- | Perform one of a match's two final bot runs: the acting bot chooses its
-- scored action against its opponent. 'runMatch' performs both runs in one
-- process; the tournament performs each in its own child process, and both
-- paths call this function, so they produce the same actions. If bot code
-- throws an exception, the caller receives it, and a run that goes over its
-- simulate-call limit throws 'SimulateCallLimitExceeded'.
runFinalBot :: FinalRunSetup -> Bot -> Bot -> IO FinalRunResult
runFinalBot setup actingBot opponentBot = do
  let probability = setupStopProbability setup
      callLimit = setupSimulateCallLimit setup
  -- A zero probability would let a chain of simulations run forever.
  unless (probability > 0 && probability <= 1) $
    ioError
      ( userError
          "simulation stop probability must be greater than zero and at most one"
      )
  unless (callLimit >= 1) $
    ioError (userError "the simulate-call limit must be at least one")
  result <-
    runBot
      callLimit
      ( StopDecisions
          (stopDecisionsFrom probability (seedStopGenerator (setupStopSeed setup)))
      )
      (seedBotGenerator (setupBotSeed setup))
      actingBot
      opponentBot
  pure
    FinalRunResult
      { finalRunAction = botRunAction result
      , finalRunSimulateCalls = botRunSimulateCalls result
      }

-- | The infinite list of a run's stop decisions. Each decision is drawn only
-- when a simulate call takes it.
stopDecisionsFrom :: Rational -> StopGenerator -> [Bool]
stopDecisionsFrom probability = unfoldr (Just . drawStop probability)
