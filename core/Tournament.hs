-- | The pure parts of the final tournament: the round-robin match list, the
-- outcome of one final bot run, and the scoring rule. Compiling submissions
-- and running child processes belong to the osgt executable.
module Tournament
  ( PlannedMatch (..)
  , planRoundRobin
  , planTournament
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

-- | One row of the fixed match list. An entrant is identified by its
-- zero-based position: the configured strategies come first, in configuration
-- order, followed by any built-in baselines (see 'planTournament').
data PlannedMatch = PlannedMatch
  { plannedMatchId :: !MatchId
  , plannedRepetition :: !Int
  , plannedStrategyA :: !Int
  , plannedStrategyB :: !Int
  }
  deriving (Eq, Show)

-- Match IDs are assigned when the list is built, before any match runs:
-- each pair's repetitions get consecutive IDs, pair by pair. For example,
-- with strategies [x, y, z], two repetitions, and self-play, matches 1-2 are
-- x vs x, 3-4 are x vs y, 5-6 are x vs z, 7-8 are y vs y, 9-10 are y vs z,
-- and 11-12 are z vs z. An ID therefore depends only on the configuration,
-- not on the order in which matches run.
planRoundRobin :: Int -> Int -> Bool -> [PlannedMatch]
planRoundRobin strategyCount = planTournament strategyCount 0

-- | The match list when @baselineCount@ built-in baselines enter alongside
-- @strategyCount@ configured strategies, at positions @strategyCount@ onwards.
-- Every pair of entrants plays, under the same self-play rule.
--
-- The matches among the configured strategies come first, exactly as
-- 'planRoundRobin' lists them, so they keep their IDs, and therefore their
-- seeds, whether or not baselines take part. With the same seeds, a tournament
-- with baselines repeats every match of the one without and adds the matches
-- that involve a baseline. Those follow in the same pair order, with IDs
-- continuing from there. For example, with strategies [x, y, z], one baseline
-- b, one repetition, and no self-play, matches 1-3 are x vs y, x vs z, and
-- y vs z, and matches 4-6 are x vs b, y vs b, and z vs b.
planTournament :: Int -> Int -> Int -> Bool -> [PlannedMatch]
planTournament strategyCount baselineCount repetitions includeSelfPlay =
  zipWith toPlannedMatch [1 ..] rows
  where
    entrantCount = strategyCount + baselineCount
    pairs =
      [ (entrantA, entrantB)
      | entrantA <- [0 .. entrantCount - 1]
      , entrantB <- [entrantA + firstOpponentOffset .. entrantCount - 1]
      ]
    -- Baselines come after every strategy, so a pair includes a baseline
    -- exactly when its second entrant is one.
    (strategyPairs, baselinePairs) =
      List.partition (\(_, entrantB) -> entrantB < strategyCount) pairs
    rows =
      [ (repetition, entrantA, entrantB)
      | (entrantA, entrantB) <- strategyPairs ++ baselinePairs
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
  | -- | The run started more simulate calls than the tournament's limit
    -- allows and was ended. The count includes calls made by bots that the
    -- acting bot was simulating, so a bot whose simulations multiply also
    -- ends the runs of bots that simulate it.
    RunExceededSimulateCalls
  | -- | The run's heap went over the tournament's memory limit (or its stack
    -- overflowed), and the run was ended.
    RunExceededMemory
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
  , summarySimulationLimitRuns :: !Int
  , summaryMemoryLimitRuns :: !Int
  , summaryTimeoutRuns :: !Int
  , summaryCrashedRuns :: !Int
  }
  deriving (Eq, Show)

-- | Summarize each of @entrantCount@ entrants, in position order: the
-- configured strategies, then any baselines.
summarizeStrategies :: Int -> [CompletedMatch] -> [StrategySummary]
summarizeStrategies entrantCount completedMatches =
  [ List.foldl' (addMatch index) emptySummary completedMatches
  | index <- [0 .. entrantCount - 1]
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
    , summarySimulationLimitRuns = 0
    , summaryMemoryLimitRuns = 0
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
        RunFailed RunExceededSimulateCalls ->
          summary {summarySimulationLimitRuns = summarySimulationLimitRuns summary + 1}
        RunFailed RunExceededMemory ->
          summary {summaryMemoryLimitRuns = summaryMemoryLimitRuns summary + 1}
        RunFailed RunTimedOut ->
          summary {summaryTimeoutRuns = summaryTimeoutRuns summary + 1}
        RunFailed (RunCrashed _ _) ->
          summary {summaryCrashedRuns = summaryCrashedRuns summary + 1}
