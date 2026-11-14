-- | The pure parts of the final tournament: the round-robin match list, the
-- outcome of one final bot run, and the scoring rule. Compiling submissions
-- and running child processes belong to the osgt executable.
module Tournament
  ( PlannedMatch (..)
  , planRoundRobin
  , RunFailure (..)
  , RunOutcome (..)
  , scoredAction
  , CompletedMatch (..)
  , scoredPayoffs
  , StrategySummary (..)
  , summarizeStrategies
  ) where

import qualified Data.List as List
import Game (Action (C, D), payoff)
import TournamentSeeds (MatchId (..))

-- | One row of the fixed match list. A strategy is identified by its
-- zero-based position in the tournament configuration.
data PlannedMatch = PlannedMatch
  { plannedMatchId :: !MatchId
  , plannedRepetition :: !Int
  , plannedStrategyA :: !Int
  , plannedStrategyB :: !Int
  }
  deriving (Eq, Show)

-- | List every match of a round-robin among @strategyCount@ strategies. Each
-- pair of different strategies plays @repetitions@ matches; with self-play,
-- each strategy also plays @repetitions@ matches against its own copy.
--
-- Bots cannot observe which position they occupy, so each pair is listed once,
-- with the strategy that comes first in the configuration as player A.
-- Match IDs count from 1 in pair order and then repetition order. The list
-- therefore depends only on the configuration, and every match has its ID
-- before any match runs.
planRoundRobin :: Int -> Int -> Bool -> [PlannedMatch]
planRoundRobin strategyCount repetitions includeSelfPlay =
  zipWith toPlannedMatch [1 ..] rows
  where
    rows =
      [ (repetition, strategyA, strategyB)
      | strategyA <- [0 .. strategyCount - 1]
      , strategyB <- [strategyA + firstOpponentOffset .. strategyCount - 1]
      , repetition <- [1 .. repetitions]
      ]
    firstOpponentOffset = if includeSelfPlay then 0 else 1
    toPlannedMatch identifier (repetition, strategyA, strategyB) =
      PlannedMatch
        { plannedMatchId = MatchId identifier
        , plannedRepetition = repetition
        , plannedStrategyA = strategyA
        , plannedStrategyB = strategyB
        }

-- | Why a final bot run produced no action. Logs keep these cases apart even
-- though scoring treats them alike.
data RunFailure
  = -- | Bot code threw an exception. This includes an exception thrown by a
    -- bot that the acting bot was simulating, because 'GameAPI.simulate' does
    -- not catch exceptions. The text comes from the child process, which
    -- shortens it to one line.
    RunRaisedException String
  | -- | The run exceeded the tournament's wall-clock limit and was killed.
    RunTimedOut
  | -- | The child process ended without reporting a result, for example
    -- because the operating system killed it. Holds the exit code reported for
    -- the process (negative for a signal) and the start of its error output.
    RunCrashed Int String
  deriving (Eq, Show)

data RunOutcome
  = RunCompleted Action
  | RunFailed RunFailure
  deriving (Eq, Show)

-- | The action used for scoring: a run that fails for any reason counts as
-- defection. With Prisoner's Dilemma payoffs, no bot gains by failing, because
-- a failure scores exactly like D, and no bot gains by making its opponent's
-- run fail, because an opponent's D never pays more than the opponent's C.
scoredAction :: RunOutcome -> Action
scoredAction (RunCompleted action) = action
scoredAction (RunFailed _) = D

-- | One match whose two final bot runs both finished, successfully or not.
data CompletedMatch = CompletedMatch
  { completedPlan :: !PlannedMatch
  , completedSampledDepth :: !Integer
  , completedOutcomeA :: !RunOutcome
  , completedOutcomeB :: !RunOutcome
  }
  deriving (Eq, Show)

-- | Payoffs for players A and B, calculated from the scored actions.
scoredPayoffs :: CompletedMatch -> (Int, Int)
scoredPayoffs completed =
  payoff
    (scoredAction (completedOutcomeA completed))
    (scoredAction (completedOutcomeB completed))

-- | One strategy's results over the matches it played.
data StrategySummary = StrategySummary
  { -- | Matches played. A match against its own copy counts once.
    summaryMatches :: !Int
  , -- | Final bot runs. A match against its own copy contributes two.
    summaryRuns :: !Int
  , -- | Payoff summed over matches. In a match against its own copy the
    -- strategy receives the mean of the two positions' payoffs, so its copy
    -- counts as one opponent, like every other strategy.
    summaryTotalPayoff :: !Rational
  , summaryCooperatedRuns :: !Int
  , summaryDefectedRuns :: !Int
  , summaryErrorRuns :: !Int
  , summaryTimeoutRuns :: !Int
  , summaryCrashedRuns :: !Int
  }
  deriving (Eq, Show)

-- | Summarize each of @strategyCount@ strategies, in configuration order.
summarizeStrategies :: Int -> [CompletedMatch] -> [StrategySummary]
summarizeStrategies strategyCount completedMatches =
  [ List.foldl' (addMatch index) emptySummary completedMatches
  | index <- [0 .. strategyCount - 1]
  ]

emptySummary :: StrategySummary
emptySummary =
  StrategySummary
    { summaryMatches = 0
    , summaryRuns = 0
    , summaryTotalPayoff = 0
    , summaryCooperatedRuns = 0
    , summaryDefectedRuns = 0
    , summaryErrorRuns = 0
    , summaryTimeoutRuns = 0
    , summaryCrashedRuns = 0
    }

addMatch :: Int -> StrategySummary -> CompletedMatch -> StrategySummary
addMatch index summary completed
  | strategyA == index && strategyB == index =
      addMatchPayoff
        (fromIntegral (payoffA + payoffB) / 2)
        (addRun outcomeB (addRun outcomeA summary))
  | strategyA == index =
      addMatchPayoff (fromIntegral payoffA) (addRun outcomeA summary)
  | strategyB == index =
      addMatchPayoff (fromIntegral payoffB) (addRun outcomeB summary)
  | otherwise = summary
  where
    plan = completedPlan completed
    strategyA = plannedStrategyA plan
    strategyB = plannedStrategyB plan
    outcomeA = completedOutcomeA completed
    outcomeB = completedOutcomeB completed
    (payoffA, payoffB) = scoredPayoffs completed

addMatchPayoff :: Rational -> StrategySummary -> StrategySummary
addMatchPayoff matchPayoff summary =
  summary
    { summaryMatches = summaryMatches summary + 1
    , summaryTotalPayoff = summaryTotalPayoff summary + matchPayoff
    }

addRun :: RunOutcome -> StrategySummary -> StrategySummary
addRun outcome summary =
  counted {summaryRuns = summaryRuns summary + 1}
  where
    counted =
      case outcome of
        RunCompleted C ->
          summary {summaryCooperatedRuns = summaryCooperatedRuns summary + 1}
        RunCompleted D ->
          summary {summaryDefectedRuns = summaryDefectedRuns summary + 1}
        RunFailed (RunRaisedException _) ->
          summary {summaryErrorRuns = summaryErrorRuns summary + 1}
        RunFailed RunTimedOut ->
          summary {summaryTimeoutRuns = summaryTimeoutRuns summary + 1}
        RunFailed (RunCrashed _ _) ->
          summary {summaryCrashedRuns = summaryCrashedRuns summary + 1}
