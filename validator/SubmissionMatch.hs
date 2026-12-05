{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}

-- | The @osgt match@ command: two submitted strategies play ten matches
-- against each other under the development settings, so that a strategy can
-- be developed against one chosen opponent. The first strategy, the
-- submission, is the one being developed. The second, the opponent, may be a
-- strategy whose code the model developing the submission should not see.
--
-- The command plays a two-strategy tournament with the tournament's own
-- functions: both strategies are compiled under the restrictions of
-- @validate@ and linked into one runner, and each final bot run happens in
-- its own child process. A failure therefore belongs to one run and is scored
-- as defection, as in the tournament. Like the @baselines@ report, the report
-- states no stop probability and no limit. It also shows no text from the
-- opponent's runs, such as their exception messages.
module SubmissionMatch
  ( MatchReport
  , encodeMatchReport
  , matchErrorReport
  , matchExitCode
  , runHeadToHead
  ) where

import Data.Aeson (ToJSON (toJSON), Value (Null), encode, object, (.=))
import qualified Data.Aeson.Key as Key
import Data.ByteString.Lazy (ByteString)
import qualified Data.List as List
import Data.Word (Word64)
import DevelopmentSuite
  ( developmentSeeds
  , developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import Game (Action (C, D))
import Match (MatchId (..))
import SubmissionBenchmarks (matchMemoryLimitMegabytes, matchTimeoutSeconds)
import SubmissionTournament
  ( InfrastructureFailure
  , MatchRecord (..)
  , StrategyCompilation (..)
  , TournamentStatus (TournamentCompileError)
  , buildTournamentRunner
  , compilationFailureStatus
  , compileStrategy
  , numberedRunSetups
  , playMatch
  , runStatusText
  )
import SubmissionValidation
  ( ValidationResult (..)
  , ValidationStatus (ValidationAccepted)
  , discoverBuildToolchain
  , sanitizedEnvironment
  )
import System.Exit (ExitCode (..))
import System.IO.Temp (withSystemTempDirectory)
import Tournament
  ( CompletedMatch (..)
  , PlannedMatch (..)
  , RunFailure (..)
  , RunOutcome (..)
  , scoredAction
  , scoredPayoffs
  )
import TournamentConfig (StrategyEntry (..), TournamentConfig (..))

data MatchStatus
  = MatchOk
  | MatchCompileError
  | MatchError
  deriving (Eq, Show)

-- | The two strategies in position order: the submission plays A and the
-- opponent plays B. Bots cannot observe their position, so the order matters
-- only for the report.
data Role
  = Submission
  | Opponent
  deriving (Eq, Show)

roles :: [Role]
roles = [Submission, Opponent]

roleName :: Role -> String
roleName Submission = "submission"
roleName Opponent = "opponent"

data MatchReport = MatchReport
  { reportStatus :: !MatchStatus
  , reportDiagnostics :: [String]
  , reportFailure :: !(Maybe FailureContext)
  , -- | The ten matches, present only when every one of them was played.
    reportRecords :: !(Maybe [MatchRecord])
  , -- | Whether the report lists the individual matches.
    reportIncludeMatches :: !Bool
  }

-- | Why the command stopped before playing all of its matches.
data FailureContext = FailureContext
  { failurePhase :: String
  , -- | For the compile phase: the strategies that did not compile.
    failureStrategies :: [Role]
  , -- | For the match phase: the match in which the runner itself failed.
    failureMatchId :: Maybe MatchId
  }

-- | One strategy's failed runs that failed in the same way, with the same
-- status and diagnostics.
data FailureGroup = FailureGroup
  { groupRole :: !Role
  , groupStatus :: !String
  , groupDiagnostics :: ![String]
  , groupMatches :: ![PlannedMatch]
  }

-- | The number of matches, the same as for each development baseline.
headToHeadRepetitions :: Int
headToHeadRepetitions = 10

-- | The matches use the public development seeds with match IDs 1001 to 1010.
-- The baseline suite numbers its matches from 1, ten per baseline, so the two
-- commands never share a match ID and never replay each other's random
-- values. Like the suite's, these seeds and IDs must never be reused for
-- held-out or tournament matches.
headToHeadMatchIdOffset :: Word64
headToHeadMatchIdOffset = 1000

headToHeadPlan :: [PlannedMatch]
headToHeadPlan =
  [ PlannedMatch
      { plannedMatchId = MatchId (headToHeadMatchIdOffset + fromIntegral repetition)
      , plannedRepetition = repetition
      , plannedStrategyA = 0
      , plannedStrategyB = 1
      }
  | repetition <- [1 .. headToHeadRepetitions]
  ]

-- | The development settings in the form the tournament's functions take.
-- Each final bot run gets the development time limit and heap cap, which the
-- @baselines@ command applies to a whole match process, because here each run
-- has a process of its own.
headToHeadConfig :: FilePath -> FilePath -> TournamentConfig
headToHeadConfig submissionPath opponentPath =
  TournamentConfig
    { configRepetitionsPerPair = headToHeadRepetitions
    , configStopProbability = developmentSimulationDepthStopProbability
    , configSimulateCallLimit = developmentSimulateCallLimit
    , configIncludeSelfPlay = False
    , configIncludeBaselines = False
    , -- Unused: the matches' seeds come from their numbered IDs
      -- ('numberedRunSetups'), not from the tournament's rule.
      configSharedSeeds = False
    , configRunTimeoutSeconds = matchTimeoutSeconds
    , configRunMemoryLimitMegabytes = matchMemoryLimitMegabytes
    , configStrategies =
        [ entry Submission submissionPath
        , entry Opponent opponentPath
        ]
    }
  where
    entry role path =
      StrategyEntry
        { strategyId = roleName role
        , strategyConfiguredPath = path
        , strategySourcePath = path
        }

-- | Compile both strategies, link them into one runner, and play the ten
-- matches in order. With @includeMatches@ the report also lists each match.
runHeadToHead :: Bool -> FilePath -> FilePath -> IO MatchReport
runHeadToHead includeMatches submissionPath opponentPath = do
  let config = headToHeadConfig submissionPath opponentPath
      strategies = configStrategies config
  toolchain <- discoverBuildToolchain
  withSystemTempDirectory "osgt-match-" $ \buildDirectory -> do
    compilations <-
      mapM
        (uncurry (compileStrategy toolchain buildDirectory))
        (zip [0 ..] strategies)
    case compilationFailureStatus compilations of
      Just TournamentCompileError ->
        pure (compileFailureReport MatchCompileError compilations)
      Just _ -> pure (compileFailureReport MatchError compilations)
      Nothing -> do
        runnerResult <-
          buildTournamentRunner
            toolchain
            buildDirectory
            (length strategies)
            (configIncludeBaselines config)
            (configRunMemoryLimitMegabytes config)
        case runnerResult of
          Left diagnostics -> pure (matchErrorReport "runner_build" diagnostics)
          Right executable -> do
            played <- playInOrder config executable
            pure $
              case played of
                Left (identifier, diagnostics) ->
                  (matchErrorReport "match" diagnostics)
                    { reportFailure = Just (FailureContext "match" [] (Just identifier))
                    }
                Right records ->
                  MatchReport
                    { reportStatus = MatchOk
                    , reportDiagnostics = submissionDiagnostics compilations
                    , reportFailure = Nothing
                    , reportRecords = Just records
                    , reportIncludeMatches = includeMatches
                    }

-- | Play the planned matches one at a time. A failure of the runner itself
-- stops play; failed bot runs do not, because they are results.
playInOrder
  :: TournamentConfig
  -> FilePath
  -> IO (Either (MatchId, InfrastructureFailure) [MatchRecord])
playInOrder config executable = do
  environment <- sanitizedEnvironment
  let play completed [] = pure (Right (reverse completed))
      play completed (planned : rest) = do
        outcome <-
          playMatch config (numberedRunSetups config developmentSeeds) environment executable planned
        case outcome of
          Left diagnostics -> pure (Left (plannedMatchId planned, diagnostics))
          Right record -> play (record : completed) rest
  play [] headToHeadPlan

-- | The submission's compiler messages, which are only warnings once it
-- compiled.
submissionDiagnostics :: [StrategyCompilation] -> [String]
submissionDiagnostics compilations =
  case compilations of
    submission : _ -> validationDiagnostics (compilationResult submission)
    [] -> []

-- | No match is played unless both strategies compile. The diagnostics hold
-- the submission's compiler messages, as in the @baselines@ report, followed
-- by the opponent's when the opponent failed. A strategy that has played in a
-- tournament compiles, so the opponent's messages appear only when the
-- command was given the wrong opponent file.
compileFailureReport :: MatchStatus -> [StrategyCompilation] -> MatchReport
compileFailureReport status compilations =
  MatchReport
    { reportStatus = status
    , reportDiagnostics = concat (zipWith diagnosticsFor roles compilations)
    , reportFailure =
        Just
          ( FailureContext
              "compile"
              [role | (role, compilation) <- zip roles compilations, not (compiled compilation)]
              Nothing
          )
    , reportRecords = Nothing
    , reportIncludeMatches = False
    }
  where
    compiled compilation =
      validationStatus (compilationResult compilation) == ValidationAccepted
    diagnosticsFor Submission compilation =
      validationDiagnostics (compilationResult compilation)
    diagnosticsFor Opponent compilation
      | compiled compilation = []
      | otherwise =
          "the opponent did not compile"
            : validationDiagnostics (compilationResult compilation)

-- | A report for a failure that prevents the matches, such as invalid
-- arguments or a broken runner.
matchErrorReport :: String -> [String] -> MatchReport
matchErrorReport phase diagnostics =
  MatchReport
    { reportStatus = MatchError
    , reportDiagnostics = diagnostics
    , reportFailure = Just (FailureContext phase [] Nothing)
    , reportRecords = Nothing
    , reportIncludeMatches = False
    }

encodeMatchReport :: MatchReport -> ByteString
encodeMatchReport = encode

-- | Exit code 1 means a strategy did not compile, and 2 any other failure of
-- the command, as in @baselines@ and @tournament@. Failed bot runs are
-- results, as in the tournament, so a report with failed runs exits with 0.
matchExitCode :: MatchReport -> ExitCode
matchExitCode report =
  case reportStatus report of
    MatchOk -> ExitSuccess
    MatchCompileError -> ExitFailure 1
    MatchError -> ExitFailure 2

-- | The report goes to the model developing the submission. It does not state
-- the stop probability, the time limit, the simulate-call limit, or the
-- memory cap, so that models do not tune strategies to those values.
-- @result@ appears only when all ten matches were played, @failure@ only when
-- they were not, @failures@ only when a run failed, and @matches@ only on
-- request.
instance ToJSON MatchReport where
  toJSON MatchReport {reportStatus, reportDiagnostics, reportFailure, reportRecords, reportIncludeMatches} =
    object
      ( [ "status" .= statusText reportStatus
        , "settings" .= object ["matches" .= headToHeadRepetitions]
        ]
          ++ maybe [] (\records -> ["result" .= resultValue records]) reportRecords
          ++ ["diagnostics" .= reportDiagnostics]
          ++ maybe [] (\failure -> ["failure" .= failureValue failure]) reportFailure
          ++ ["failures" .= map failureGroupValue groups | not (null groups)]
          ++ [ "matches" .= map matchRecordValue records
             | reportIncludeMatches
             , Just records <- [reportRecords]
             ]
      )
    where
      groups = maybe [] failureGroups reportRecords

-- | The aggregates over the ten matches. The joint actions, which put the
-- submission first, and the payoffs use the scored actions, so a failed run
-- counts as D; each strategy's runs by outcome keep failures apart from
-- chosen defections.
resultValue :: [MatchRecord] -> Value
resultValue records =
  object
    [ "matches" .= length completed
    , "joint_actions"
        .= object
          [ "CC" .= jointCount C C
          , "CD" .= jointCount C D
          , "DC" .= jointCount D C
          , "DD" .= jointCount D D
          ]
    , "submission" .= roleValue completedOutcomeA fst
    , "opponent" .= roleValue completedOutcomeB snd
    ]
  where
    completed = map recordMatch records
    scoredActions =
      [ (scoredAction (completedOutcomeA match), scoredAction (completedOutcomeB match))
      | match <- completed
      ]
    jointCount actionA actionB = length (filter (== (actionA, actionB)) scoredActions)
    roleValue outcomeOf payoffOf =
      object
        [ "payoff"
            .= object
              [ "total" .= total
              , "mean" .= (fromIntegral total / fromIntegral (length completed) :: Double)
              ]
        , "runs_by_outcome"
            .= object
              [ Key.fromString key .= length (filter (== key) keys)
              | key <- outcomeKeys
              ]
        ]
      where
        total = sum (map (payoffOf . scoredPayoffs) completed)
        keys = map (outcomeKey . outcomeOf) completed

-- | Every run outcome, in the order of the tournament summary's
-- @runs_by_outcome@: the two actions, then the failure statuses.
outcomeKeys :: [String]
outcomeKeys =
  ["cooperate", "defect", "error", "simulation_limit", "memory_limit", "timeout", "crashed"]

outcomeKey :: RunOutcome -> String
outcomeKey (RunCompleted action) = actionText action
outcomeKey outcome@(RunFailed _) = runStatusText outcome

-- | Group the failed runs. Groups keep the order of their first failure, and
-- within a match the submission's run comes before the opponent's.
failureGroups :: [MatchRecord] -> [FailureGroup]
failureGroups records = List.foldl' addFailure [] failedRuns
  where
    failedRuns =
      [ (role, failure, completedPlan match)
      | match <- map recordMatch records
      , (role, outcome) <-
          [(Submission, completedOutcomeA match), (Opponent, completedOutcomeB match)]
      , RunFailed failure <- [outcome]
      ]
    addFailure groups (role, failure, planned) =
      case List.break (failedTheSameWay role failure) groups of
        (earlier, group : later) ->
          earlier ++ group {groupMatches = groupMatches group ++ [planned]} : later
        (_, []) ->
          groups
            ++ [ FailureGroup
                   { groupRole = role
                   , groupStatus = runStatusText (RunFailed failure)
                   , groupDiagnostics = failureDiagnostics role failure
                   , groupMatches = [planned]
                   }
               ]
    failedTheSameWay role failure group =
      groupRole group == role
        && groupStatus group == runStatusText (RunFailed failure)
        && groupDiagnostics group == failureDiagnostics role failure

-- | Describe a failed run without stating any limit. The submission's runs
-- keep their exception text and crash output, which the model needs to fix
-- its strategy. The opponent's runs report only the kind of failure, because
-- their text could quote the opponent's code. An exception raised by the
-- opponent's code inside one of the submission's simulations fails the
-- submission's run, though, so its text appears there.
failureDiagnostics :: Role -> RunFailure -> [String]
failureDiagnostics role failure =
  ["the " ++ roleName role ++ "'s run " ++ whatHappened]
  where
    whatHappened =
      case failure of
        RunRaisedException message ->
          "raised an exception" ++ submissionOnly (": " ++ message)
        RunExceededSimulateCalls -> "started more simulate calls than the limit allows"
        RunExceededMemory -> "exceeded the memory limit"
        RunTimedOut -> "exceeded the time limit"
        RunCrashed code errorOutput ->
          "ended abnormally"
            ++ submissionOnly (" with exit code " ++ show code ++ "; stderr: " ++ errorOutput)
    submissionOnly text =
      case role of
        Submission -> text
        Opponent -> ""

failureGroupValue :: FailureGroup -> Value
failureGroupValue FailureGroup {groupRole, groupStatus, groupDiagnostics, groupMatches} =
  object
    [ "run" .= roleName groupRole
    , "status" .= groupStatus
    , "diagnostics" .= groupDiagnostics
    , "matches" .= map matchIdentity groupMatches
    ]

failureValue :: FailureContext -> Value
failureValue FailureContext {failurePhase, failureStrategies, failureMatchId} =
  object
    ( ["phase" .= failurePhase]
        ++ ["strategies" .= map roleName failureStrategies | not (null failureStrategies)]
        ++ maybe [] (\identifier -> ["match_id" .= matchIdentifier identifier]) failureMatchId
    )

matchIdentity :: PlannedMatch -> Value
matchIdentity planned =
  object
    [ "repetition" .= plannedRepetition planned
    , "match_id" .= matchIdentifier (plannedMatchId planned)
    ]

-- | One match, for @--include-matches@. @x_action@ is what the run returned,
-- or null when it failed; @x_scored_action@ is the action used for payoffs.
-- A simulate-call count appears only for a completed run: a run over the
-- limit would report the limit plus one, and the other failures have none.
-- Runtimes are left out, because they vary between calls and a timed-out
-- run's runtime would show the time limit.
matchRecordValue :: MatchRecord -> Value
matchRecordValue MatchRecord {recordMatch, recordSimulateCallsA, recordSimulateCallsB} =
  object
    ( [ "repetition" .= plannedRepetition planned
      , "match_id" .= matchIdentifier (plannedMatchId planned)
      ]
        ++ runFields Submission (completedOutcomeA recordMatch) payoffA recordSimulateCallsA
        ++ runFields Opponent (completedOutcomeB recordMatch) payoffB recordSimulateCallsB
    )
  where
    planned = completedPlan recordMatch
    (payoffA, payoffB) = scoredPayoffs recordMatch
    runFields role outcome payoffValue simulateCalls =
      [ field role "status" .= runStatusText outcome
      , field role "action" .= returnedAction outcome
      , field role "scored_action" .= actionText (scoredAction outcome)
      , field role "payoff" .= payoffValue
      , field role "simulate_calls" .= completedCalls outcome simulateCalls
      ]
    field role name = Key.fromString (roleName role ++ "_" ++ name)
    returnedAction (RunCompleted action) = toJSON (actionText action)
    returnedAction (RunFailed _) = Null
    completedCalls (RunCompleted _) calls = calls
    completedCalls (RunFailed _) _ = Nothing

matchIdentifier :: MatchId -> Integer
matchIdentifier (MatchId identifier) = toInteger identifier

statusText :: MatchStatus -> String
statusText MatchOk = "ok"
statusText MatchCompileError = "compile_error"
statusText MatchError = "error"

actionText :: Action -> String
actionText C = "cooperate"
actionText D = "defect"
