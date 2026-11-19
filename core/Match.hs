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
  , StopSeed
  , FinalRunSetup (..)
  , finalRunSetup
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
  ( BotRunResult (botRunAction)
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
  , StopSeed
  , TournamentSeeds (..)
  , deriveBotSeed
  , deriveStopSeed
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

-- | Derive each position's run setup from the match ID and the tournament
-- seeds, run both bots, then calculate their payoffs. If any code throws an
-- exception, 'runMatch' lets the caller receive it.
runMatch
  :: TournamentSeeds
  -> MatchConfig
  -> Bot
  -> Bot
  -> IO MatchResult
runMatch tournamentSeeds config botA botB = do
  actionA <-
    runFinalBot (finalRunSetup tournamentSeeds config BotA) botA botB
  actionB <-
    runFinalBot (finalRunSetup tournamentSeeds config BotB) botB botA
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

-- | Everything one final bot run needs besides its two bots: the probability
-- that each of its simulate calls stops, and the secret seeds of its two
-- random streams. The tournament parent derives it and sends it to the child
-- process that performs the run.
data FinalRunSetup = FinalRunSetup
  { setupStopProbability :: !Rational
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

-- | Perform one of a match's two final bot runs: the acting bot chooses its
-- scored action against its opponent. 'runMatch' performs both runs in one
-- process; the tournament performs each in its own child process, and both
-- paths call this function, so they produce the same actions. If bot code
-- throws an exception, the caller receives it.
runFinalBot :: FinalRunSetup -> Bot -> Bot -> IO Action
runFinalBot setup actingBot opponentBot = do
  let probability = setupStopProbability setup
  -- A zero probability would let a chain of simulations run forever.
  unless (probability > 0 && probability <= 1) $
    ioError
      ( userError
          "simulation stop probability must be greater than zero and at most one"
      )
  result <-
    runBot
      ( StopDecisions
          (stopDecisionsFrom probability (seedStopGenerator (setupStopSeed setup)))
      )
      (seedBotGenerator (setupBotSeed setup))
      actingBot
      opponentBot
  pure (botRunAction result)

-- | The infinite list of a run's stop decisions. Each decision is drawn only
-- when a simulate call takes it.
stopDecisionsFrom :: Rational -> StopGenerator -> [Bool]
stopDecisionsFrom probability = unfoldr (Just . drawStop probability)
