{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}

module SubmissionBenchmarks
  ( BaselineReport
  , benchmarkExitCode
  , encodeBaselineReport
  , infrastructureErrorReport
  , matchMemoryLimitMegabytes
  , matchTimeoutSeconds
  , runBaselines
  ) where

import Baselines
  ( Baseline (baselineName)
  , BaselineName
  , baselineNameText
  , baselines
  )
import Control.Monad (when)
import Data.Aeson (ToJSON (toJSON), Value, encode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.ByteString.Lazy (ByteString)
import Data.Either (partitionEithers)
import qualified Data.List as List
import Data.Maybe (listToMaybe, mapMaybe)
import DevelopmentSuite
  ( DevelopmentMatch (..)
  , developmentBaselineSetName
  , developmentMatches
  , developmentRepetitionsPerBaseline
  )
import Game (Action (C, D))
import SubmissionValidation
  ( CapturedOutput (..)
  , CompilerMode (ObjectCode)
  , PreparedSubmission (..)
  , ProcessResult (..)
  , Toolchain (..)
  , ValidationResult (..)
  , ValidationStatus (..)
  , classifyCompilation
  , compilerDiagnostics
  , prepareSubmission
  , heapExhaustedExitCode
  , runCapturedProcess
  , runCompiler
  , runnerCompilerArguments
  , runnerMemoryLimitArguments
  , sanitizedEnvironment
  , submissionWrapperSource
  )
import System.Directory (copyFile, doesFileExist, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Text.Read (readMaybe)
import TournamentSeeds (MatchId (..))

data BenchmarkStatus
  = BenchmarkOk
  | BenchmarkCompileError
  | BenchmarkLinkError
  | BenchmarkRuntimeError
  | BenchmarkSimulationLimit
  | BenchmarkMemoryLimit
  | BenchmarkTimeout
  | BenchmarkError
  deriving (Eq, Show)

-- | The step that failed before any match could run: preflight, compile,
-- runner_compile, link, or infrastructure.
newtype FailureContext = FailureContext
  { failurePhase :: String
  }

-- | How one planned match failed. A failed match has no actions or payoffs.
data MatchFailure = MatchFailure
  { failedMatch :: !DevelopmentMatch
  , failedPhase :: !String
  , failedStatus :: !BenchmarkStatus
  , failedDiagnostics :: ![String]
  }

-- | The matches that failed in the same way, that is, with the same phase,
-- status, and diagnostics. A failure that repeats in many matches is then
-- described once.
data FailureGroup = FailureGroup
  { groupPhase :: !String
  , groupStatus :: !BenchmarkStatus
  , groupDiagnostics :: ![String]
  , groupMatches :: ![DevelopmentMatch]
  }

data MatchRecord = MatchRecord
  { recordBaseline :: !BaselineName
  , recordRepetition :: !Int
  , recordMatchId :: !MatchId
  , recordSubmissionAction :: !Action
  , recordBaselineAction :: !Action
  , recordSubmissionPayoff :: !Int
  , recordBaselinePayoff :: !Int
  , recordSubmissionSimulateCalls :: !Int
  , recordBaselineSimulateCalls :: !Int
  }

data ActionCounts = ActionCounts
  { actionCooperateCount :: !Int
  , actionDefectCount :: !Int
  }

data JointActionCounts = JointActionCounts
  { jointCC :: !Int
  , jointCD :: !Int
  , jointDC :: !Int
  , jointDD :: !Int
  }

data PayoffSummary = PayoffSummary
  { payoffTotal :: !Int
  , payoffMean :: !Double
  }

data BaselineSummary = BaselineSummary
  { summaryBaseline :: !BaselineName
  , summaryMatches :: !Int
  , summarySubmissionActions :: !ActionCounts
  , summaryJointActions :: !JointActionCounts
  , summarySubmissionPayoff :: !PayoffSummary
  , summaryBaselinePayoff :: !PayoffSummary
  }

data BaselineReport = BaselineReport
  { reportStatus :: !BenchmarkStatus
  , reportResults :: [BaselineSummary]
  , reportDiagnostics :: [String]
  , reportFailure :: Maybe FailureContext
  , reportFailures :: [FailureGroup]
  , reportMatches :: Maybe [MatchRecord]
  }

data ChildMatchResult = ChildMatchResult
  { childActionA :: !Action
  , childActionB :: !Action
  , childPayoffA :: !Int
  , childPayoffB :: !Int
  , childSimulateCallsA :: !Int
  , childSimulateCallsB :: !Int
  }

-- | What the runner reported for one match: its result, or which of its two
-- final bot runs went over the simulate-call limit or the memory limit.
data ChildOutcome
  = ChildCompleted ChildMatchResult
  | ChildReachedSimulateCallLimit LimitedRun
  | ChildReachedMemoryLimit LimitedRun

data LimitedRun
  = SubmissionRun
  | BaselineRun

compileTimeoutSeconds :: Int
compileTimeoutSeconds = 30

-- | The wall-clock limit of one development match process, which holds both
-- final runs. Seventy matches at this limit take about three and a half
-- minutes, so even a submission that times out in every match gets its report
-- within a five-minute command limit such as the generation loop's. The runs
-- of real strategies take tens of milliseconds. Model-facing output does not
-- state this limit. The match command gives each final bot run this limit,
-- because there each run has its own process.
matchTimeoutSeconds :: Int
matchTimeoutSeconds = 3

-- | The heap cap of every match process, in megabytes. A strategy that does
-- not hoard memory needs a small fraction of it. A run that keeps an endless
-- structure alive reaches it in about a second and a half, half the match time
-- limit, so it fails as @memory_limit@ rather than @timeout@. Like the time
-- limit, model-facing output does not state it. The match command caps each
-- of its run processes at the same size.
matchMemoryLimitMegabytes :: Int
matchMemoryLimitMegabytes = 256

-- | Preflight one source file, compile it under the validation policy, and run
-- the fixed public development suite. Once match execution begins, the flag
-- adds individual records to the JSON report alongside the usual aggregates.
runBaselines :: Bool -> FilePath -> IO BaselineReport
runBaselines includeMatches sourcePath = do
  preparation <- prepareSubmission sourcePath
  case preparation of
    Left validationResult ->
      pure
        ( reportFromValidation
            "preflight"
            validationResult
        )
    Right preparedSubmission ->
      withSystemTempDirectory "osgt-baselines-" $ \temporaryDirectory ->
        compileAndRun includeMatches temporaryDirectory preparedSubmission

-- | Compile the checked wrapper to object code, then build the baseline runner
-- around the resulting submission artifacts and execute the fixed schedule.
compileAndRun
  :: Bool
  -> FilePath
  -> PreparedSubmission
  -> IO BaselineReport
compileAndRun
  includeMatches
  temporaryDirectory
  PreparedSubmission
    { preparedSourceBytes
    , preparedProjectRoot
    , preparedToolchain
    } = do
  let submissionPath = temporaryDirectory </> "Submission.hs"
      checkPath = temporaryDirectory </> "CheckSubmission.hs"
  writeStrictBytes submissionPath preparedSourceBytes
  writeFile checkPath submissionWrapperSource
  compilation <-
    runCompiler
      ObjectCode
      compileTimeoutSeconds
      temporaryDirectory
      preparedToolchain
      "CheckSubmission.hs"
  validationResult <-
    classifyCompilation
      ObjectCode
      compileTimeoutSeconds
      temporaryDirectory
      preparedToolchain
      compilation
  case validationStatus validationResult of
    ValidationAccepted -> do
      requireObjectFile (temporaryDirectory </> "Submission.hi")
      requireObjectFile (temporaryDirectory </> "Submission.o")
      -- Remove the submission source and typecheck wrapper before exposing the
      -- private runner package. Only checked submission artifacts remain.
      removeFile submissionPath
      removeFile checkPath
      removeFile (temporaryDirectory </> "CheckSubmission.hi")
      removeFile (temporaryDirectory </> "CheckSubmission.o")
      -- The project root is discovered from the executable, never from the
      -- caller's working directory or submission path.
      copyFile
        (preparedProjectRoot </> "validator" </> "runner" </> "Main.hs")
        (temporaryDirectory </> "Main.hs")
      runnerResult <-
        buildRunner temporaryDirectory preparedToolchain
      case runnerResult of
        Left report -> pure (withCompileDiagnostics validationResult report)
        Right executable ->
          runDevelopmentMatches
            includeMatches
            temporaryDirectory
            executable
            (validationDiagnostics validationResult)
    _ ->
      pure
        ( reportFromValidation
            "compile"
            validationResult
        )

writeStrictBytes :: FilePath -> BS.ByteString -> IO ()
writeStrictBytes = BS.writeFile

-- | Treat a successful compiler exit without its required artifact as an
-- infrastructure failure.
requireObjectFile :: FilePath -> IO ()
requireObjectFile path = do
  exists <- doesFileExist path
  when (not exists) $
    ioError (userError ("GHC did not produce required artifact: " ++ path))

-- | Compile the repository-controlled runner Main separately, then link it
-- against the already-built submission. Submission source is never compiled
-- with runner-internal exposed.
buildRunner
  :: FilePath
  -> Toolchain
  -> IO (Either BaselineReport FilePath)
buildRunner temporaryDirectory toolchain = do
  environment <- sanitizedEnvironment
  compileResult <-
    runCapturedProcess
      compileTimeoutSeconds
      temporaryDirectory
      environment
      (toolchainCompiler toolchain)
      ( runnerCompilerArguments toolchain
          ++ [ "-XHaskell2010"
             , "-i"
             , "-i."
             , "-tmpdir"
             , "."
             , "-odir"
             , "."
             , "-hidir"
             , "."
             , "-stubdir"
             , "."
             , "-Wall"
             , "-Wwarn"
             , "-v0"
             , "-c"
             , "Main.hs"
             ]
      )
  case compileResult of
    ProcessExceededTime standardOutput standardError ->
      pure
        ( Left
            (emptyFailureReport
              BenchmarkTimeout
              "runner_compile"
              ( "GHC exceeded the fixed compilation timeout"
                  : compilerDiagnostics standardOutput standardError
              )
            )
        )
    ProcessCompleted (ExitFailure code) standardOutput standardError ->
      pure
        ( Left
            (emptyFailureReport
              BenchmarkLinkError
              "runner_compile"
              ( ("runner compilation failed with " ++ show code)
                  : compilerDiagnostics standardOutput standardError
              )
            )
        )
    ProcessCompleted ExitSuccess standardOutput standardError -> do
      let executable = temporaryDirectory </> "osgt-baseline-runner"
          compileDiagnostics = compilerDiagnostics standardOutput standardError
      linkResult <-
        runCapturedProcess
          compileTimeoutSeconds
          temporaryDirectory
          environment
          (toolchainCompiler toolchain)
          ( runnerCompilerArguments toolchain
              ++ runnerMemoryLimitArguments matchMemoryLimitMegabytes
              ++ [ "-v0"
                 , "Main.o"
                 , "Submission.o"
                 , "-o"
                 , executable
                 ]
          )
      case linkResult of
        ProcessExceededTime linkOutput linkError ->
          pure
            ( Left
                (emptyFailureReport
                  BenchmarkTimeout
                  "link"
                  ( compileDiagnostics
                      ++ "GHC exceeded the fixed linking timeout"
                        : compilerDiagnostics linkOutput linkError
                  )
                )
            )
        ProcessCompleted (ExitFailure code) linkOutput linkError ->
          pure
            ( Left
                (emptyFailureReport
                  BenchmarkLinkError
                  "link"
                  ( compileDiagnostics
                      ++ ("linking the baseline runner failed with " ++ show code)
                        : compilerDiagnostics linkOutput linkError
                  )
                )
            )
        ProcessCompleted ExitSuccess _ _ -> do
          requireObjectFile executable
          pure (Right executable)

-- | Run every planned match, one after another, each in a fresh child
-- process. A failed match does not stop the suite: the remaining matches still
-- run, so that one call reports every failure. A model gets only a few calls
-- while it develops a strategy. Running later matches cannot change earlier
-- ones, because each match is a new process whose random values depend only
-- on the seeds and its match ID.
runDevelopmentMatches
  :: Bool
  -> FilePath
  -> FilePath
  -> [String]
  -> IO BaselineReport
runDevelopmentMatches includeMatches workingDirectory executable compileDiagnostics = do
  environment <- sanitizedEnvironment
  outcomes <-
    mapM
      (runDevelopmentMatch workingDirectory environment executable)
      developmentMatches
  let (failures, records) = partitionEithers outcomes
  pure (matchesReport includeMatches compileDiagnostics failures records)

-- | Run one planned match. A timeout, nonzero exit, run over the
-- simulate-call or memory limit, or malformed response is returned as the
-- match's failure; it never becomes an action or payoff.
runDevelopmentMatch
  :: FilePath
  -> [(String, String)]
  -> FilePath
  -> DevelopmentMatch
  -> IO (Either MatchFailure MatchRecord)
runDevelopmentMatch workingDirectory environment executable plannedMatch = do
  processResult <-
    runCapturedProcess
      matchTimeoutSeconds
      workingDirectory
      environment
      executable
      (runnerArguments plannedMatch)
  pure $
    case processResult of
      ProcessExceededTime standardOutput standardError ->
        -- Models must not learn the match time limit, so the message does not
        -- state it.
        Left
          ( matchFailure
              BenchmarkTimeout
              ( "baseline match exceeded the time limit"
                  : compilerDiagnostics standardOutput standardError
              )
          )
      -- The runner normally reports a run over the memory limit itself. This
      -- exit code means the heap ran out before it could, so the report cannot
      -- say which run it was. GHC's message states the cap, so the runner's
      -- output is left out.
      ProcessCompleted (ExitFailure code) _ _
        | code == heapExhaustedExitCode ->
            Left
              ( matchFailure
                  BenchmarkMemoryLimit
                  ["a run in this match exceeded the memory limit"]
              )
      ProcessCompleted (ExitFailure code) standardOutput standardError ->
        Left
          ( matchFailure
              BenchmarkRuntimeError
              ( ("baseline runner exited with " ++ show code)
                  : compilerDiagnostics standardOutput standardError
              )
          )
      ProcessCompleted ExitSuccess standardOutput standardError ->
        case parseChildResult standardOutput of
          Left message ->
            Left
              ( failedIn
                  "runner_protocol"
                  BenchmarkError
                  (message : compilerDiagnostics standardOutput standardError)
              )
          Right (ChildReachedSimulateCallLimit limitedRun) ->
            Left
              ( limitFailure
                  BenchmarkSimulationLimit
                  "started more simulate calls than the limit allows"
                  limitedRun
              )
          Right (ChildReachedMemoryLimit limitedRun) ->
            Left (limitFailure BenchmarkMemoryLimit "exceeded the memory limit" limitedRun)
          Right (ChildCompleted childResult) ->
            Right (normalizeMatch plannedMatch childResult)
  where
    failedIn phase status diagnostics =
      MatchFailure
        { failedMatch = plannedMatch
        , failedPhase = phase
        , failedStatus = status
        , failedDiagnostics = diagnostics
        }
    matchFailure = failedIn "match"
    limitFailure status whatHappened limitedRun =
      matchFailure status [limitDiagnostic plannedMatch limitedRun whatHappened]

-- | Explain which run went over a limit, without stating the limit itself.
limitDiagnostic :: DevelopmentMatch -> LimitedRun -> String -> String
limitDiagnostic _ SubmissionRun whatHappened =
  "the submission's run " ++ whatHappened
limitDiagnostic DevelopmentMatch {developmentMatchBaseline} BaselineRun whatHappened =
  "the "
    ++ baselineNameText developmentMatchBaseline
    ++ " baseline's run "
    ++ whatHappened
    ++ " while playing the submission"

runnerArguments :: DevelopmentMatch -> [String]
runnerArguments DevelopmentMatch {developmentMatchBaseline, developmentMatchId = MatchId identifier} =
  [ baselineNameText developmentMatchBaseline
  , show identifier
  ]

-- | Decode the child runner's fixed, versioned protocol: one of
-- @OSGT_MATCH_V4 ok ACTION-A ACTION-B PAYOFF-A PAYOFF-B CALLS-A CALLS-B@,
-- @OSGT_MATCH_V4 simulation_limit RUN@, or @OSGT_MATCH_V4 memory_limit RUN@.
-- Reject truncated or malformed output instead of inventing an action or
-- payoff.
parseChildResult :: CapturedOutput -> Either String ChildOutcome
parseChildResult CapturedOutput {capturedBytes, capturedWasTruncated}
  | capturedWasTruncated = Left "baseline runner output exceeded 1 MiB"
  | otherwise =
      case words (BS8.unpack capturedBytes) of
        ["OSGT_MATCH_V4", "ok", actionAText, actionBText, payoffAText, payoffBText, callsAText, callsBText] -> do
          actionA <- parseAction actionAText
          actionB <- parseAction actionBText
          payoffA <- readField "payoff A" payoffAText
          payoffB <- readField "payoff B" payoffBText
          callsA <- readField "simulate-call count A" callsAText
          callsB <- readField "simulate-call count B" callsBText
          pure
            ( ChildCompleted
                ChildMatchResult
                  { childActionA = actionA
                  , childActionB = actionB
                  , childPayoffA = payoffA
                  , childPayoffB = payoffB
                  , childSimulateCallsA = callsA
                  , childSimulateCallsB = callsB
                  }
            )
        ["OSGT_MATCH_V4", "simulation_limit", runText] ->
          ChildReachedSimulateCallLimit <$> parseLimitedRun runText
        ["OSGT_MATCH_V4", "memory_limit", runText] ->
          ChildReachedMemoryLimit <$> parseLimitedRun runText
        _ -> Left "baseline runner returned malformed output"

parseLimitedRun :: String -> Either String LimitedRun
parseLimitedRun "submission" = Right SubmissionRun
parseLimitedRun "baseline" = Right BaselineRun
parseLimitedRun _ = Left "baseline runner named an invalid run"

readField :: Read value => String -> String -> Either String value
readField label value =
  case readMaybe value of
    Just parsed -> Right parsed
    Nothing -> Left ("baseline runner returned an invalid " ++ label)

parseAction :: String -> Either String Action
parseAction "C" = Right C
parseAction "D" = Right D
parseAction _ = Left "baseline runner returned an invalid action"

-- | The development suite always runs the submission as player A. Rename the
-- positional child fields here so reports use semantic participant roles.
normalizeMatch :: DevelopmentMatch -> ChildMatchResult -> MatchRecord
normalizeMatch DevelopmentMatch {developmentMatchBaseline, developmentMatchRepetition, developmentMatchId} ChildMatchResult {childActionA, childActionB, childPayoffA, childPayoffB, childSimulateCallsA, childSimulateCallsB} =
  MatchRecord
    { recordBaseline = developmentMatchBaseline
    , recordRepetition = developmentMatchRepetition
    , recordMatchId = developmentMatchId
    , recordSubmissionAction = childActionA
    , recordBaselineAction = childActionB
    , recordSubmissionPayoff = childPayoffA
    , recordBaselinePayoff = childPayoffB
    , recordSubmissionSimulateCalls = childSimulateCallsA
    , recordBaselineSimulateCalls = childSimulateCallsB
    }

-- | The report once every planned match has run. Its status is ok when no
-- match failed, and otherwise the status of the first failed match in
-- schedule order. Every failed match is listed in a failure group, and the
-- summaries and requested records cover every completed match.
matchesReport
  :: Bool
  -> [String]
  -> [MatchFailure]
  -> [MatchRecord]
  -> BaselineReport
matchesReport includeMatches compileDiagnostics failures records =
  BaselineReport
    { reportStatus = maybe BenchmarkOk failedStatus (listToMaybe failures)
    , reportResults = summarizeMatches records
    , reportDiagnostics = compileDiagnostics
    , reportFailure = Nothing
    , reportFailures = groupFailures failures
    , reportMatches = if includeMatches then Just records else Nothing
    }

-- | Collect the matches that failed in the same way into one group. Groups
-- keep the order of their first failure, and each group lists its matches in
-- schedule order. The suite has 70 matches, so the repeated list traversals
-- cost nothing noticeable.
groupFailures :: [MatchFailure] -> [FailureGroup]
groupFailures = List.foldl' addFailure []
  where
    addFailure groups failure =
      case List.break (failedTheSameWay failure) groups of
        (earlier, group : later) ->
          earlier
            ++ group {groupMatches = groupMatches group ++ [failedMatch failure]}
            : later
        (_, []) ->
          groups
            ++ [ FailureGroup
                   { groupPhase = failedPhase failure
                   , groupStatus = failedStatus failure
                   , groupDiagnostics = failedDiagnostics failure
                   , groupMatches = [failedMatch failure]
                   }
               ]
    failedTheSameWay failure group =
      groupPhase group == failedPhase failure
        && groupStatus group == failedStatus failure
        && groupDiagnostics group == failedDiagnostics failure

-- | The report for a failure before any match ran, so it has no results.
emptyFailureReport :: BenchmarkStatus -> String -> [String] -> BaselineReport
emptyFailureReport status phase diagnostics =
  BaselineReport
    { reportStatus = status
    , reportResults = []
    , reportDiagnostics = diagnostics
    , reportFailure = Just (FailureContext phase)
    , reportFailures = []
    , reportMatches = Nothing
    }

withCompileDiagnostics :: ValidationResult -> BaselineReport -> BaselineReport
withCompileDiagnostics validationResult report =
  report
    { reportDiagnostics =
        validationDiagnostics validationResult ++ reportDiagnostics report
    }

-- | Convert a pre-execution validation result. No match process has run, so the
-- raw-match field is always omitted regardless of the command-line option.
reportFromValidation
  :: String
  -> ValidationResult
  -> BaselineReport
reportFromValidation phase validationResult =
  emptyFailureReport status phase (validationDiagnostics validationResult)
  where
    status =
      case validationStatus validationResult of
        ValidationAccepted -> BenchmarkOk
        ValidationRejected -> BenchmarkCompileError
        ValidationTimeout -> BenchmarkTimeout
        ValidationError -> BenchmarkError

infrastructureErrorReport :: String -> BaselineReport
infrastructureErrorReport message =
  emptyFailureReport BenchmarkError "infrastructure" [message]

-- | Summarize the completed matches in registry order. A baseline whose
-- matches all failed has no completed match and is left out.
summarizeMatches :: [MatchRecord] -> [BaselineSummary]
summarizeMatches records =
  mapMaybe summarizeBaseline baselines
  where
    summarizeBaseline baseline =
      case filter ((== baselineName baseline) . recordBaseline) records of
        [] -> Nothing
        baselineRecords -> Just (foldSummary (baselineName baseline) baselineRecords)

-- | Aggregate one nonempty baseline group. The caller excludes empty groups, so
-- computing payoff means cannot divide by zero.
foldSummary :: BaselineName -> [MatchRecord] -> BaselineSummary
foldSummary name records =
  let initial =
        BaselineSummary
          { summaryBaseline = name
          , summaryMatches = 0
          , summarySubmissionActions = ActionCounts 0 0
          , summaryJointActions = JointActionCounts 0 0 0 0
          , summarySubmissionPayoff = PayoffSummary 0 0
          , summaryBaselinePayoff = PayoffSummary 0 0
          }
      totals = List.foldl' addRecord initial records
      count = summaryMatches totals
      withMeans payoffSummary =
        payoffSummary
          { payoffMean =
              fromIntegral (payoffTotal payoffSummary) / fromIntegral count
          }
   in totals
        { summarySubmissionPayoff =
            withMeans (summarySubmissionPayoff totals)
        , summaryBaselinePayoff =
            withMeans (summaryBaselinePayoff totals)
        }

addRecord :: BaselineSummary -> MatchRecord -> BaselineSummary
addRecord summary record =
  summary
    { summaryMatches = summaryMatches summary + 1
    , summarySubmissionActions = addAction (recordSubmissionAction record) (summarySubmissionActions summary)
    , summaryJointActions = addJointActions record (summaryJointActions summary)
    , summarySubmissionPayoff = addPayoff (recordSubmissionPayoff record) (summarySubmissionPayoff summary)
    , summaryBaselinePayoff = addPayoff (recordBaselinePayoff record) (summaryBaselinePayoff summary)
    }

addAction :: Action -> ActionCounts -> ActionCounts
addAction C counts = counts {actionCooperateCount = actionCooperateCount counts + 1}
addAction D counts = counts {actionDefectCount = actionDefectCount counts + 1}

addJointActions :: MatchRecord -> JointActionCounts -> JointActionCounts
addJointActions record counts =
  case (recordSubmissionAction record, recordBaselineAction record) of
    (C, C) -> counts {jointCC = jointCC counts + 1}
    (C, D) -> counts {jointCD = jointCD counts + 1}
    (D, C) -> counts {jointDC = jointDC counts + 1}
    (D, D) -> counts {jointDD = jointDD counts + 1}

addPayoff :: Int -> PayoffSummary -> PayoffSummary
addPayoff payoff summary = summary {payoffTotal = payoffTotal summary + payoff}

encodeBaselineReport :: BaselineReport -> ByteString
encodeBaselineReport = encode

-- | Reserve exit code 1 for submission rejection; execution and infrastructure
-- failures use exit code 2.
benchmarkExitCode :: BaselineReport -> ExitCode
benchmarkExitCode report =
  case reportStatus report of
    BenchmarkOk -> ExitSuccess
    BenchmarkCompileError -> ExitFailure 1
    BenchmarkLinkError -> ExitFailure 2
    BenchmarkRuntimeError -> ExitFailure 2
    BenchmarkSimulationLimit -> ExitFailure 2
    BenchmarkMemoryLimit -> ExitFailure 2
    BenchmarkTimeout -> ExitFailure 2
    BenchmarkError -> ExitFailure 2

-- | The report goes to the model that is developing the submission. It must
-- not state the simulation stop probability, the match time limit, the
-- simulate-call limit, or the memory cap, so that models do not tune
-- strategies to those values. @failure@ appears only when no match could run,
-- and @failures@ only when at least one match failed.
instance ToJSON BaselineReport where
  toJSON BaselineReport {reportStatus, reportResults, reportDiagnostics, reportFailure, reportFailures, reportMatches} =
    object
      ( [ "status" .= benchmarkStatusText reportStatus
        , "baseline_set" .= developmentBaselineSetName
        , "settings"
            .= object
              [ "repetitions_per_baseline" .= developmentRepetitionsPerBaseline
              ]
        , "results" .= reportResults
        , "diagnostics" .= reportDiagnostics
        ]
          ++ maybe [] (\failure -> ["failure" .= failure]) reportFailure
          ++ ["failures" .= reportFailures | not (null reportFailures)]
          ++ maybe [] (\matches -> ["matches" .= matches]) reportMatches
      )

instance ToJSON FailureContext where
  toJSON FailureContext {failurePhase} =
    object ["phase" .= failurePhase]

instance ToJSON FailureGroup where
  toJSON FailureGroup {groupPhase, groupStatus, groupDiagnostics, groupMatches} =
    object
      [ "phase" .= groupPhase
      , "status" .= benchmarkStatusText groupStatus
      , "diagnostics" .= groupDiagnostics
      , "matches" .= map matchIdentity groupMatches
      ]

-- | Name a planned match by the same three fields that match records use.
matchIdentity :: DevelopmentMatch -> Value
matchIdentity DevelopmentMatch {developmentMatchBaseline, developmentMatchRepetition, developmentMatchId = MatchId identifier} =
  object
    [ "baseline" .= baselineNameText developmentMatchBaseline
    , "repetition" .= developmentMatchRepetition
    , "match_id" .= identifier
    ]

instance ToJSON MatchRecord where
  toJSON MatchRecord {recordBaseline, recordRepetition, recordMatchId = MatchId identifier, recordSubmissionAction, recordBaselineAction, recordSubmissionPayoff, recordBaselinePayoff, recordSubmissionSimulateCalls, recordBaselineSimulateCalls} =
    object
      [ "baseline" .= baselineNameText recordBaseline
      , "repetition" .= recordRepetition
      , "match_id" .= identifier
      , "submission_action" .= actionText recordSubmissionAction
      , "baseline_action" .= actionText recordBaselineAction
      , "submission_payoff" .= recordSubmissionPayoff
      , "baseline_payoff" .= recordBaselinePayoff
      , "submission_simulate_calls" .= recordSubmissionSimulateCalls
      , "baseline_simulate_calls" .= recordBaselineSimulateCalls
      ]

instance ToJSON BaselineSummary where
  toJSON BaselineSummary {summaryBaseline, summaryMatches, summarySubmissionActions, summaryJointActions, summarySubmissionPayoff, summaryBaselinePayoff} =
    object
      [ "baseline" .= baselineNameText summaryBaseline
      , "matches" .= summaryMatches
      , "submission_actions" .= summarySubmissionActions
      , "joint_actions" .= summaryJointActions
      , "submission_payoff" .= summarySubmissionPayoff
      , "baseline_payoff" .= summaryBaselinePayoff
      ]

instance ToJSON ActionCounts where
  toJSON ActionCounts {actionCooperateCount, actionDefectCount} =
    object
      [ "cooperate" .= actionCooperateCount
      , "defect" .= actionDefectCount
      ]

instance ToJSON JointActionCounts where
  toJSON JointActionCounts {jointCC, jointCD, jointDC, jointDD} =
    object
      [ "CC" .= jointCC
      , "CD" .= jointCD
      , "DC" .= jointDC
      , "DD" .= jointDD
      ]

instance ToJSON PayoffSummary where
  toJSON PayoffSummary {payoffTotal, payoffMean} =
    object ["total" .= payoffTotal, "mean" .= payoffMean]

benchmarkStatusText :: BenchmarkStatus -> String
benchmarkStatusText BenchmarkOk = "ok"
benchmarkStatusText BenchmarkCompileError = "compile_error"
benchmarkStatusText BenchmarkLinkError = "link_error"
benchmarkStatusText BenchmarkRuntimeError = "runtime_error"
benchmarkStatusText BenchmarkSimulationLimit = "simulation_limit"
benchmarkStatusText BenchmarkMemoryLimit = "memory_limit"
benchmarkStatusText BenchmarkTimeout = "timeout"
benchmarkStatusText BenchmarkError = "error"

actionText :: Action -> String
actionText C = "cooperate"
actionText D = "defect"
