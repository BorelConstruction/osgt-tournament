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
  , identicalPlayGroups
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
-- and 11-12 are z vs z. An ID only names a match in the logs: the tournament
-- derives a match's seeds from its entrants' IDs and its repetition
-- ('TournamentSeeds.MatchKey'), so neither the IDs nor this order affect any
-- result.
planRoundRobin :: Int -> Int -> Bool -> [PlannedMatch]
planRoundRobin strategyCount = planTournament strategyCount 0

-- | The match list when @baselineCount@ built-in baselines enter alongside
-- @strategyCount@ configured strategies, at positions @strategyCount@ onwards.
-- Every pair of entrants plays, under the same self-play rule.
--
-- The matches among the configured strategies come first, exactly as
-- 'planRoundRobin' lists them, so they keep their IDs whether or not
-- baselines take part, and a report lists them in the same places. The
-- matches that involve a baseline follow in the same pair order, with IDs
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

-- | Groups of entrants that played in exactly the same way, for a tournament
-- with shared seeds ('TournamentSeeds.SharedSeeds'), where every run of a
-- repetition receives the same random values. Each match comes with the
-- simulate calls of its runs A and B, when known. The caller must pass every
-- match of a completed tournament.
--
-- Two entrants belong together when swapping them changes no run. For every
-- other entrant and repetition, their runs against that entrant ended the
-- same way, with the same action or kind of failure and the same simulate
-- calls, and so did that entrant's runs against each of them. Their runs
-- against each other must match too, and so must their runs against their own
-- copies when self-play is on. Failure text is not compared: an exception's
-- text names the package unit of the strategy that raised it.
--
-- Swaps compose, so belonging together is an equivalence, and each entrant is
-- compared only with the first member of each group. Groups list entrant
-- positions in increasing order and are ordered by their first members; only
-- groups of two or more appear. With independent seeds the result means
-- little, because entrants that play the same way still face different random
-- values.
identicalPlayGroups :: Int -> [(CompletedMatch, Maybe Int, Maybe Int)] -> [[Int]]
identicalPlayGroups entrantCount matches =
  [ members
  | (_, members@(_ : _ : _)) <- List.foldl' place [] [0 .. entrantCount - 1]
  ]
  where
    place groups entrant =
      case break (\(first, _) -> playsLike first entrant) groups of
        (before, (first, members) : after) ->
          before ++ (first, members ++ [entrant]) : after
        (_, []) -> groups ++ [(entrant, [entrant])]

    -- Each entrant's runs as (other entrant, repetition, slot, run), sorted
    -- by the first three. Slot 0 holds the entrant's own run and slot 1 the
    -- other entrant's; in a match against its own copy, slot 0 holds player
    -- A's run.
    profiles = map profileOf [0 .. entrantCount - 1]
    profileOf entrant =
      List.sortOn
        (\(other, repetition, slot, _) -> (other, repetition, slot))
        (concatMap (entriesFor entrant) matches)
    entriesFor entrant (completed, callsA, callsB)
      | entrantA == entrant && entrantB == entrant =
          [(entrant, repetition, 0 :: Int, runA), (entrant, repetition, 1, runB)]
      | entrantA == entrant = [(entrantB, repetition, 0, runA), (entrantB, repetition, 1, runB)]
      | entrantB == entrant = [(entrantA, repetition, 0, runB), (entrantA, repetition, 1, runA)]
      | otherwise = []
      where
        plan = completedPlan completed
        entrantA = plannedStrategyA plan
        entrantB = plannedStrategyB plan
        repetition = plannedRepetition plan
        runA = (withoutFailureText (completedOutcomeA completed), callsA)
        runB = (withoutFailureText (completedOutcomeB completed), callsB)

    -- Whether swapping x and y changes no run. Their runs against each other
    -- must agree in both directions, their self-play runs must agree, and
    -- every other entrant must see the same runs with each of them.
    playsLike x y =
      runsWith x y == runsWith y x
        && runsWith x x == runsWith y y
        && runsWithOthers x == runsWithOthers y
      where
        runsWith entrant other =
          [ (repetition, slot, run)
          | (opponent, repetition, slot, run) <- profiles !! entrant
          , opponent == other
          ]
        runsWithOthers entrant =
          [ entry
          | entry@(opponent, _, _, _) <- profiles !! entrant
          , opponent /= x
          , opponent /= y
          ]

-- | A run outcome without the parts that may differ between entrants that
-- play in the same way: an exception's text names the strategy's package
-- unit, and a crash's exit code and error output come from the operating
-- system.
withoutFailureText :: RunOutcome -> RunOutcome
withoutFailureText (RunFailed (RunRaisedException _)) = RunFailed (RunRaisedException "")
withoutFailureText (RunFailed (RunCrashed _ _)) = RunFailed (RunCrashed 0 "")
withoutFailureText outcome = outcome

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
