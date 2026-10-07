{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}

module SubmissionBenchmarks
  ( BaselineReport
  , benchmarkExitCode
  , encodeBaselineReport
  , infrastructureErrorReport
  , runBaselines
  ) where

import Baselines
  ( Baseline (baselineName)
  , BaselineName
  , baselineNameText
  , baselines
  )
import Control.Monad (when)
import Data.Aeson (ToJSON (toJSON), encode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.ByteString.Lazy (ByteString)
import qualified Data.List as List
import Data.Maybe (mapMaybe)
import Data.Ratio (denominator, numerator)
import DevelopmentSuite
  ( DevelopmentMatch (..)
  , SubmissionPosition (..)
  , developmentBaselineSetVersion
  , developmentMatches
  , developmentRepetitionsPerPosition
  , developmentSimulationDepthStopProbability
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
  , runCapturedProcess
  , runCompiler
  , sanitizedEnvironment
  , submissionWrapperSource
  )
import System.Directory (doesFileExist, removeFile)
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
  | BenchmarkTimeout
  | BenchmarkError
  deriving (Eq, Show)

data FailureContext = FailureContext
  { failurePhase :: String
  , failureMatch :: Maybe DevelopmentMatch
  }

data MatchRecord = MatchRecord
  { recordBaseline :: !BaselineName
  , recordSubmissionPosition :: !SubmissionPosition
  , recordRepetition :: !Int
  , recordMatchId :: !MatchId
  , recordSampledDepth :: !Integer
  , recordSubmissionAction :: !Action
  , recordBaselineAction :: !Action
  , recordSubmissionPayoff :: !Int
  , recordBaselinePayoff :: !Int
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

data PositionCounts = PositionCounts
  { positionACount :: !Int
  , positionBCount :: !Int
  }

data PayoffSummary = PayoffSummary
  { payoffTotal :: !Int
  , payoffMean :: !Double
  }

data BaselineSummary = BaselineSummary
  { summaryBaseline :: !BaselineName
  , summaryMatches :: !Int
  , summaryPositions :: !PositionCounts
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
  , reportMatches :: Maybe [MatchRecord]
  }

data ChildMatchResult = ChildMatchResult
  { childSampledDepth :: !Integer
  , childActionA :: !Action
  , childActionB :: !Action
  , childPayoffA :: !Int
  , childPayoffB :: !Int
  }

compileTimeoutSeconds :: Int
compileTimeoutSeconds = 30

matchTimeoutSeconds :: Int
matchTimeoutSeconds = 5

runBaselines :: Bool -> FilePath -> IO BaselineReport
runBaselines includeMatches sourcePath = do
  preparation <- prepareSubmission sourcePath
  case preparation of
    Left validationResult ->
      pure
        ( reportFromValidation
            includeMatches
            "preflight"
            validationResult
        )
    Right preparedSubmission ->
      withSystemTempDirectory "osgt-baselines-" $ \temporaryDirectory ->
        compileAndRun includeMatches temporaryDirectory preparedSubmission

compileAndRun
  :: Bool
  -> FilePath
  -> PreparedSubmission
  -> IO BaselineReport
compileAndRun includeMatches temporaryDirectory PreparedSubmission {preparedSourceBytes, preparedToolchain} = do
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
      removeFile submissionPath
      removeFile checkPath
      removeFile (temporaryDirectory </> "CheckSubmission.hi")
      removeFile (temporaryDirectory </> "CheckSubmission.o")
      writeFile
        (temporaryDirectory </> "Main.hs")
        trustedRunnerSource
      runnerResult <-
        buildTrustedRunner temporaryDirectory preparedToolchain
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
            includeMatches
            "compile"
            validationResult
        )

writeStrictBytes :: FilePath -> BS.ByteString -> IO ()
writeStrictBytes = BS.writeFile

requireObjectFile :: FilePath -> IO ()
requireObjectFile path = do
  exists <- doesFileExist path
  when (not exists) $
    ioError (userError ("GHC did not produce required artifact: " ++ path))

buildTrustedRunner
  :: FilePath
  -> Toolchain
  -> IO (Either BaselineReport FilePath)
buildTrustedRunner temporaryDirectory toolchain = do
  environment <- sanitizedEnvironment
  compileResult <-
    runCapturedProcess
      compileTimeoutSeconds
      temporaryDirectory
      environment
      (toolchainCompiler toolchain)
      ( trustedCompilerArguments toolchain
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
              "trusted_runner_compile"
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
              "trusted_runner_compile"
              ( ("trusted runner compilation failed with " ++ show code)
                  : compilerDiagnostics standardOutput standardError
              )
            )
        )
    ProcessCompleted ExitSuccess standardOutput standardError -> do
      let executable = temporaryDirectory </> "osgt-baseline-runner.exe"
          compileDiagnostics = compilerDiagnostics standardOutput standardError
      linkResult <-
        runCapturedProcess
          compileTimeoutSeconds
          temporaryDirectory
          environment
          (toolchainCompiler toolchain)
          ( trustedCompilerArguments toolchain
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

trustedCompilerArguments :: Toolchain -> [String]
trustedCompilerArguments Toolchain {toolchainStorePackageDb, toolchainLocalPackageDb, toolchainBaseUnitId, toolchainPublicUnitId, toolchainRunnerUnitId} =
  [ "-package-env=-"
  , "-clear-package-db"
  , "-global-package-db"
  , "-package-db"
  , toolchainStorePackageDb
  , "-package-db"
  , toolchainLocalPackageDb
  , "-hide-all-packages"
  , "-package-id"
  , toolchainBaseUnitId
  , "-package-id"
  , toolchainPublicUnitId
  , "-package-id"
  , toolchainRunnerUnitId
  ]

runDevelopmentMatches
  :: Bool
  -> FilePath
  -> FilePath
  -> [String]
  -> IO BaselineReport
runDevelopmentMatches includeMatches workingDirectory executable compileDiagnostics = do
  environment <- sanitizedEnvironment
  go environment [] developmentMatches
  where
    go _ completed [] =
      pure
        (makeReport
          includeMatches
          BenchmarkOk
          compileDiagnostics
          Nothing
          (reverse completed)
        )
    go environment completed (plannedMatch : remainingMatches) = do
      processResult <-
        runCapturedProcess
          matchTimeoutSeconds
          workingDirectory
          environment
          executable
          (runnerArguments plannedMatch)
      case processResult of
        ProcessExceededTime standardOutput standardError ->
          pure
            (makeReport
              includeMatches
              BenchmarkTimeout
              ( compileDiagnostics
                  ++ "baseline match exceeded the fixed 5-second timeout"
                    : compilerDiagnostics standardOutput standardError
              )
              (Just (FailureContext "match" (Just plannedMatch)))
              (reverse completed)
            )
        ProcessCompleted (ExitFailure code) standardOutput standardError ->
          pure
            (makeReport
              includeMatches
              BenchmarkRuntimeError
              ( compileDiagnostics
                  ++ ("baseline runner exited with " ++ show code)
                    : compilerDiagnostics standardOutput standardError
              )
              (Just (FailureContext "match" (Just plannedMatch)))
              (reverse completed)
            )
        ProcessCompleted ExitSuccess standardOutput standardError ->
          case parseChildResult standardOutput of
            Left message ->
              pure
                (makeReport
                  includeMatches
                  BenchmarkError
                  ( compileDiagnostics
                      ++ (message : compilerDiagnostics standardOutput standardError)
                  )
                  (Just (FailureContext "runner_protocol" (Just plannedMatch)))
                  (reverse completed)
                )
            Right childResult ->
              go
                environment
                (normalizeMatch plannedMatch childResult : completed)
                remainingMatches

runnerArguments :: DevelopmentMatch -> [String]
runnerArguments DevelopmentMatch {developmentMatchBaseline, developmentMatchSubmissionPosition, developmentMatchId = MatchId identifier} =
  [ baselineNameText developmentMatchBaseline
  , positionText developmentMatchSubmissionPosition
  , show identifier
  ]

parseChildResult :: CapturedOutput -> Either String ChildMatchResult
parseChildResult CapturedOutput {capturedBytes, capturedWasTruncated}
  | capturedWasTruncated = Left "baseline runner output exceeded 1 MiB"
  | otherwise =
      case words (BS8.unpack capturedBytes) of
        ["OSGT_MATCH_V1", depthText, actionAText, actionBText, payoffAText, payoffBText] -> do
          depth <- readField "sampled depth" depthText
          actionA <- parseAction actionAText
          actionB <- parseAction actionBText
          payoffA <- readField "payoff A" payoffAText
          payoffB <- readField "payoff B" payoffBText
          pure
            ChildMatchResult
              { childSampledDepth = depth
              , childActionA = actionA
              , childActionB = actionB
              , childPayoffA = payoffA
              , childPayoffB = payoffB
              }
        _ -> Left "baseline runner returned malformed output"

readField :: Read value => String -> String -> Either String value
readField label value =
  case readMaybe value of
    Just parsed -> Right parsed
    Nothing -> Left ("baseline runner returned an invalid " ++ label)

parseAction :: String -> Either String Action
parseAction "C" = Right C
parseAction "D" = Right D
parseAction _ = Left "baseline runner returned an invalid action"

normalizeMatch :: DevelopmentMatch -> ChildMatchResult -> MatchRecord
normalizeMatch DevelopmentMatch {developmentMatchBaseline, developmentMatchSubmissionPosition, developmentMatchRepetition, developmentMatchId} ChildMatchResult {childSampledDepth, childActionA, childActionB, childPayoffA, childPayoffB} =
  case developmentMatchSubmissionPosition of
    SubmissionA ->
      makeRecord childActionA childActionB childPayoffA childPayoffB
    SubmissionB ->
      makeRecord childActionB childActionA childPayoffB childPayoffA
  where
    makeRecord submissionAction baselineAction submissionPayoff baselinePayoff =
      MatchRecord
        { recordBaseline = developmentMatchBaseline
        , recordSubmissionPosition = developmentMatchSubmissionPosition
        , recordRepetition = developmentMatchRepetition
        , recordMatchId = developmentMatchId
        , recordSampledDepth = childSampledDepth
        , recordSubmissionAction = submissionAction
        , recordBaselineAction = baselineAction
        , recordSubmissionPayoff = submissionPayoff
        , recordBaselinePayoff = baselinePayoff
        }

makeReport
  :: Bool
  -> BenchmarkStatus
  -> [String]
  -> Maybe FailureContext
  -> [MatchRecord]
  -> BaselineReport
makeReport includeMatches status diagnostics failure records =
  BaselineReport
    { reportStatus = status
    , reportResults = summarizeMatches records
    , reportDiagnostics = diagnostics
    , reportFailure = failure
    , reportMatches = if includeMatches then Just records else Nothing
    }

emptyFailureReport :: BenchmarkStatus -> String -> [String] -> BaselineReport
emptyFailureReport status phase diagnostics =
  makeReport False status diagnostics (Just (FailureContext phase Nothing)) []

withCompileDiagnostics :: ValidationResult -> BaselineReport -> BaselineReport
withCompileDiagnostics validationResult report =
  report
    { reportDiagnostics =
        validationDiagnostics validationResult ++ reportDiagnostics report
    }

reportFromValidation
  :: Bool
  -> String
  -> ValidationResult
  -> BaselineReport
reportFromValidation includeMatches phase validationResult =
  makeReport
    includeMatches
    status
    (validationDiagnostics validationResult)
    (Just (FailureContext phase Nothing))
    []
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

summarizeMatches :: [MatchRecord] -> [BaselineSummary]
summarizeMatches records =
  mapMaybe summarizeBaseline baselines
  where
    summarizeBaseline baseline =
      case filter ((== baselineName baseline) . recordBaseline) records of
        [] -> Nothing
        baselineRecords -> Just (foldSummary (baselineName baseline) baselineRecords)

foldSummary :: BaselineName -> [MatchRecord] -> BaselineSummary
foldSummary name records =
  let initial =
        BaselineSummary
          { summaryBaseline = name
          , summaryMatches = 0
          , summaryPositions = PositionCounts 0 0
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
    , summaryPositions = addPosition (recordSubmissionPosition record) (summaryPositions summary)
    , summarySubmissionActions = addAction (recordSubmissionAction record) (summarySubmissionActions summary)
    , summaryJointActions = addJointActions record (summaryJointActions summary)
    , summarySubmissionPayoff = addPayoff (recordSubmissionPayoff record) (summarySubmissionPayoff summary)
    , summaryBaselinePayoff = addPayoff (recordBaselinePayoff record) (summaryBaselinePayoff summary)
    }

addPosition :: SubmissionPosition -> PositionCounts -> PositionCounts
addPosition SubmissionA counts = counts {positionACount = positionACount counts + 1}
addPosition SubmissionB counts = counts {positionBCount = positionBCount counts + 1}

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

benchmarkExitCode :: BaselineReport -> ExitCode
benchmarkExitCode report =
  case reportStatus report of
    BenchmarkOk -> ExitSuccess
    BenchmarkCompileError -> ExitFailure 1
    BenchmarkLinkError -> ExitFailure 2
    BenchmarkRuntimeError -> ExitFailure 2
    BenchmarkTimeout -> ExitFailure 2
    BenchmarkError -> ExitFailure 2

instance ToJSON BaselineReport where
  toJSON BaselineReport {reportStatus, reportResults, reportDiagnostics, reportFailure, reportMatches} =
    object
      ( [ "status" .= benchmarkStatusText reportStatus
        , "baseline_set" .= developmentBaselineSetVersion
        , "settings"
            .= object
              [ "repetitions_per_position" .= developmentRepetitionsPerPosition
              , "simulation_depth_stop_probability"
                  .= rationalText developmentSimulationDepthStopProbability
              ]
        , "results" .= reportResults
        , "diagnostics" .= reportDiagnostics
        ]
          ++ maybe [] (\failure -> ["failure" .= failure]) reportFailure
          ++ maybe [] (\matches -> ["matches" .= matches]) reportMatches
      )

instance ToJSON FailureContext where
  toJSON FailureContext {failurePhase, failureMatch} =
    object
      ( ["phase" .= failurePhase]
          ++ case failureMatch of
            Nothing -> []
            Just DevelopmentMatch {developmentMatchBaseline, developmentMatchSubmissionPosition, developmentMatchRepetition, developmentMatchId = MatchId identifier} ->
              [ "baseline" .= baselineNameText developmentMatchBaseline
              , "submission_position" .= positionText developmentMatchSubmissionPosition
              , "repetition" .= developmentMatchRepetition
              , "match_id" .= identifier
              ]
      )

instance ToJSON MatchRecord where
  toJSON MatchRecord {recordBaseline, recordSubmissionPosition, recordRepetition, recordMatchId = MatchId identifier, recordSampledDepth, recordSubmissionAction, recordBaselineAction, recordSubmissionPayoff, recordBaselinePayoff} =
    object
      [ "baseline" .= baselineNameText recordBaseline
      , "submission_position" .= positionText recordSubmissionPosition
      , "repetition" .= recordRepetition
      , "match_id" .= identifier
      , "sampled_simulation_depth" .= recordSampledDepth
      , "submission_action" .= actionText recordSubmissionAction
      , "baseline_action" .= actionText recordBaselineAction
      , "submission_payoff" .= recordSubmissionPayoff
      , "baseline_payoff" .= recordBaselinePayoff
      ]

instance ToJSON BaselineSummary where
  toJSON BaselineSummary {summaryBaseline, summaryMatches, summaryPositions, summarySubmissionActions, summaryJointActions, summarySubmissionPayoff, summaryBaselinePayoff} =
    object
      [ "baseline" .= baselineNameText summaryBaseline
      , "matches" .= summaryMatches
      , "submission_positions" .= summaryPositions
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

instance ToJSON PositionCounts where
  toJSON PositionCounts {positionACount, positionBCount} =
    object ["A" .= positionACount, "B" .= positionBCount]

instance ToJSON PayoffSummary where
  toJSON PayoffSummary {payoffTotal, payoffMean} =
    object ["total" .= payoffTotal, "mean" .= payoffMean]

benchmarkStatusText :: BenchmarkStatus -> String
benchmarkStatusText BenchmarkOk = "ok"
benchmarkStatusText BenchmarkCompileError = "compile_error"
benchmarkStatusText BenchmarkLinkError = "link_error"
benchmarkStatusText BenchmarkRuntimeError = "runtime_error"
benchmarkStatusText BenchmarkTimeout = "timeout"
benchmarkStatusText BenchmarkError = "error"

positionText :: SubmissionPosition -> String
positionText SubmissionA = "A"
positionText SubmissionB = "B"

actionText :: Action -> String
actionText C = "cooperate"
actionText D = "defect"

rationalText :: Rational -> String
rationalText value =
  show (numerator value) ++ "/" ++ show (denominator value)

trustedRunnerSource :: String
trustedRunnerSource =
  unlines
    [ "module Main (main) where"
    , ""
    , "import Baselines (Baseline (..), baselineNameText, baselines)"
    , "import Data.List (find)"
    , "import Data.Word (Word64)"
    , "import DevelopmentSuite"
    , "  ( developmentSeeds"
    , "  , developmentSimulationDepthStopProbability"
    , "  )"
    , "import Match"
    , "  ( MatchConfig (..)"
    , "  , MatchId (..)"
    , "  , MatchResult (..)"
    , "  , runMatch"
    , "  )"
    , "import qualified Submission"
    , "import System.Environment (getArgs)"
    , "import Text.Read (readMaybe)"
    , ""
    , "main :: IO ()"
    , "main = do"
    , "  arguments <- getArgs"
    , "  case arguments of"
    , "    [baselineText, positionText, identifierText] -> do"
    , "      baseline <- requireBaseline baselineText"
    , "      identifier <- requireMatchId identifierText"
    , "      let config ="
    , "            MatchConfig"
    , "              { matchId = MatchId identifier"
    , "              , matchSimulationDepthStopProbability ="
    , "                  developmentSimulationDepthStopProbability"
    , "              }"
    , "      result <-"
    , "        case positionText of"
    , "          \"A\" ->"
    , "            runMatch developmentSeeds config Submission.submission (baselineBot baseline)"
    , "          \"B\" ->"
    , "            runMatch developmentSeeds config (baselineBot baseline) Submission.submission"
    , "          _ -> ioError (userError \"invalid submission position\")"
    , "      putStrLn (renderResult result)"
    , "    _ -> ioError (userError \"invalid trusted runner arguments\")"
    , ""
    , "requireBaseline :: String -> IO Baseline"
    , "requireBaseline label ="
    , "  case find ((== label) . baselineNameText . baselineName) baselines of"
    , "    Just baseline -> pure baseline"
    , "    Nothing -> ioError (userError \"unknown trusted baseline\")"
    , ""
    , "requireMatchId :: String -> IO Word64"
    , "requireMatchId encoded ="
    , "  case readMaybe encoded of"
    , "    Just identifier -> pure identifier"
    , "    Nothing -> ioError (userError \"invalid trusted match ID\")"
    , ""
    , "renderResult :: MatchResult -> String"
    , "renderResult result ="
    , "  unwords"
    , "    [ \"OSGT_MATCH_V1\""
    , "    , show (matchSampledSimulationDepth result)"
    , "    , show (matchActionA result)"
    , "    , show (matchActionB result)"
    , "    , show (matchPayoffA result)"
    , "    , show (matchPayoffB result)"
    , "    ]"
    ]
