{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import BotRandomness
  ( drawStop
  , sampleBotUniform
  , seedBotGenerator
  , seedStopGenerator
  )
import Control.Exception
  ( SomeException
  , displayException
  , throwIO
  , try
  )
import Control.Monad (forM_, unless, when)
import Data.Aeson
  ( Result (Error, Success)
  , Value (Array, Object, String)
  , eitherDecodeStrict'
  , fromJSON
  , object
  , toJSON
  , (.=)
  )
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import qualified Data.ByteString as BS
import Data.Foldable (toList)
import qualified Data.Map.Strict as Map
import Data.Map.Strict (Map)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import DevelopmentSuite
  ( developmentSeeds
  , developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import Match
  ( BotPosition (BotA)
  , FinalRunSetup (..)
  , MatchConfig (..)
  , MatchId (..)
  , finalRunSetup
  )
import Paths_osgt_tournament (getDataFileName)
import System.Directory
  ( copyFile
  , createDirectoryIfMissing
  , findExecutable
  , makeAbsolute
  )
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitFailure)
import System.FilePath ((</>))
import System.IO (hPutStrLn, stderr)
import System.IO.Temp (withSystemTempDirectory)
import System.Process
  ( CreateProcess (cwd)
  , proc
  , readCreateProcessWithExitCode
  )

type JsonObject = Map Text Value

data TestContext = TestContext
  { osgtExecutable :: FilePath
  }

data CommandResult = CommandResult
  { commandExitCode :: ExitCode
  , commandValue :: Value
  }

-- | One entry of a report's @failures@ list, with each failed match reduced to
-- its ID after its baseline and repetition have been checked.
data FailureGroup = FailureGroup
  { groupPhase :: Text
  , groupStatus :: Text
  , groupDiagnostics :: [Text]
  , groupMatchIds :: [Int]
  }
  deriving (Eq, Show)

main :: IO ()
main = do
  outcome <- try runAllTests
  case outcome of
    Left exception -> do
      hPutStrLn stderr ("Submission benchmark tests failed: " ++ displayException (exception :: SomeException))
      exitFailure
    Right () -> putStrLn "All submission benchmark tests passed."

runAllTests :: IO ()
runAllTests = do
  executable <- requireExecutable "osgt"
  let context = TestContext {osgtExecutable = executable}

  runNamed "reports the fixed baseline suite for an always-defect submission" $
    testAlwaysDefect context
  runNamed "reports a source preflight failure" $
    testPreflightFailure context
  runNamed "reports a submission compilation failure" $
    testCompileFailure context
  runNamed "keeps running after runtime failures and reports them all" $
    testRuntimeFailures context
  runNamed "lists every match once all of them go over the simulate-call limit" $
    testSimulationLimit context
  runNamed "reports runs over the memory limit by the run that failed" $
    testMemoryLimit context
  runNamed "keeps running after a match times out" $
    testMatchTimeout context
  runNamed "takes its status from the first failure when failures differ" $
    testMixedFailures context
  forM_ forbiddenOptions $ \arguments ->
    runNamed ("rejects fixed-policy option " ++ unwords arguments) $
      testForbiddenOption context arguments

forbiddenOptions :: [[String]]
forbiddenOptions =
  [ ["--json"]
  , ["--repetitions", "1"]
  , ["--timeout-seconds", "1"]
  , ["--compile-timeout-seconds", "1"]
  , ["--match-timeout-seconds", "1"]
  ]

testAlwaysDefect :: TestContext -> IO ()
testAlwaysDefect context =
  withSystemTempDirectory "osgt-benchmark-integration" $ \temporaryDirectory -> do
    let workingDirectory = temporaryDirectory </> "directory with spaces"
        source = workingDirectory </> "chosen strategy with spaces.hs"
    createDirectoryIfMissing True workingDirectory
    fixture <- fixturePath "always-defect.hs"
    copyFile fixture source
    originalBytes <- BS.readFile source

    writeFile
      (workingDirectory </> "Submission.hs")
      "module Submission where\nthis is deliberately invalid\n"
    writeFile
      (workingDirectory </> "GameAPI.hs")
      "module GameAPI where\ndata Bot = NeighborBot\n"
    writeFile
      (workingDirectory </> "CheckSubmission.hs")
      "module CheckSubmission where\nimport MissingNeighborModule\n"
    writeFile
      (workingDirectory </> "cabal.project")
      "this is not a valid cabal project file\n"

    result <- runBaselines context (Just workingDirectory) source []
    assertEqual "successful baseline exit code" ExitSuccess (commandExitCode result)
    assertEqual "successful baseline report" expectedAlwaysDefectReport (commandValue result)
    finalBytes <- BS.readFile source
    assertEqual "baseline evaluation changed the submitted file" originalBytes finalBytes

expectedAlwaysDefectReport :: Value
expectedAlwaysDefectReport =
  object
    [ "status" .= ("ok" :: String)
    , "baseline_set" .= ("development" :: String)
    , "settings" .= expectedSettings
    , "results"
        -- The always-defect submission never simulates. Against it,
        -- fair and epsilon_naive_fair cooperate exactly when their one
        -- simulation stops (no epsilon draw fires in matches 41--50), exploit
        -- when its second, mirroring simulation stops, and punish only when
        -- both of its simulations stop. With p = 1/5 that happens in 1, 3, 5,
        -- and 0 of their ten matches; an independent Python implementation of
        -- the seed derivation, ChaCha20, and the stop draw gives the same
        -- counts. coin_toss uses only the bot's random values, which stop
        -- decisions do not affect.
        .= [ expectedSummary "cooperate" 10 0 30 3 0 0
           , expectedSummary "defect" 0 10 10 1 10 1
           , expectedSummary "fair" 1 9 12 1.2 9 0.9
           , expectedSummary "coin_toss" 4 6 18 1.8 6 0.6
           , expectedSummary "epsilon_naive_fair" 3 7 16 1.6 7 0.7
           , expectedSummary "exploit" 5 5 20 2 5 0.5
           , expectedSummary "punish" 0 10 10 1 10 1
           ]
    , "diagnostics" .= ([] :: [String])
    ]

-- | The report states the repetition count but not the stop probability, the
-- match time limit, or the simulate-call limit, which models must not learn.
expectedSettings :: Value
expectedSettings =
  object
    [ "repetitions_per_baseline" .= (10 :: Int)
    ]

expectedSummary
  :: String
  -> Int
  -> Int
  -> Int
  -> Double
  -> Int
  -> Double
  -> Value
expectedSummary = expectedSummaryOf 10

-- | The aggregate for one baseline against a submission that defected in
-- every completed match, so only the DC and DD cells can be nonzero.
expectedSummaryOf
  :: Int
  -> String
  -> Int
  -> Int
  -> Int
  -> Double
  -> Int
  -> Double
  -> Value
expectedSummaryOf matchCount baseline dcCount ddCount submissionTotal submissionMean baselineTotal baselineMean =
  object
    [ "baseline" .= baseline
    , "matches" .= matchCount
    , "submission_actions"
        .= object ["cooperate" .= (0 :: Int), "defect" .= matchCount]
    , "joint_actions"
        .= object
          [ "CC" .= (0 :: Int)
          , "CD" .= (0 :: Int)
          , "DC" .= dcCount
          , "DD" .= ddCount
          ]
    , "submission_payoff"
        .= object ["total" .= submissionTotal, "mean" .= submissionMean]
    , "baseline_payoff"
        .= object ["total" .= baselineTotal, "mean" .= baselineMean]
    ]

testPreflightFailure :: TestContext -> IO ()
testPreflightFailure context = do
  source <- fixturePath "reject-pragma.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "compile_error" (ExitFailure 1) "preflight" result
  assertEmptyResults report
  assertNoField "matches" report

testCompileFailure :: TestContext -> IO ()
testCompileFailure context = do
  source <- fixturePath "reject-wrong-type.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "compile_error" (ExitFailure 1) "compile" result
  assertEmptyResults report
  assertNoField "matches" report

-- The fixture makes one simulate call and raises an error when it stops. The
-- error also fires when a baseline simulates the fixture, so matches against
-- simulating baselines fail more often. Against cooperate, defect, and
-- coin_toss, which never simulate, a match fails exactly when the
-- submission's first simulate call stops. The first failure is match 15, the
-- fifth against defect, as an independent Python implementation of the stop
-- draws found; the suite runs on after it. The failures after match 15 come
-- from running this suite under the development seeds. The submission defects
-- in every match it completes.
testRuntimeFailures :: TestContext -> IO ()
testRuntimeFailures context = do
  source <- fixturePath "runtime-error-when-stopped.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertMatchFailureReport "runtime_error" result
  groups <- requireFailureGroups report
  failedIds <-
    case groups of
      [group] -> do
        assertEqual "runtime failure phase" "match" (groupPhase group)
        assertEqual "runtime failure status" "runtime_error" (groupStatus group)
        assertTrue
          "the diagnostics include the submission's error message"
          ( "osgt-baseline-runner: intentional failure when the simulation stops"
              `elem` groupDiagnostics group
          )
        pure (groupMatchIds group)
      _ -> failTest ("expected one failure group, got " ++ show groups)
  assertEqual
    "matches with a runtime failure"
    [ 15, 16, 21, 22, 23, 24, 26, 27, 29, 30, 32, 39, 41, 42, 44, 46, 47
    , 49, 50, 51, 52, 53, 54, 55, 56, 57, 59, 60, 63, 66, 68, 69, 70
    ]
    failedIds
  assertEqual
    "failures against baselines that never simulate follow the stop draws"
    (filter submissionFirstCallStops nonSimulatingMatchIds)
    (filter (`elem` nonSimulatingMatchIds) failedIds)
  completedIds <- requireCompletedMatchIds report
  assertCompletedAreTheRest failedIds completedIds
  assertField
    "summaries of every completed match"
    "results"
    ( toJSON
        [ expectedSummaryOf 10 "cooperate" 10 0 30 3 0 0
        , expectedSummaryOf 8 "defect" 0 8 8 1 8 1
        , expectedSummaryOf 2 "fair" 0 2 2 1 2 1
        , expectedSummaryOf 8 "coin_toss" 4 4 16 2 4 0.5
        , expectedSummaryOf 3 "epsilon_naive_fair" 2 1 7 (7 / 3) 1 (1 / 3)
        , expectedSummaryOf 1 "exploit" 0 1 1 1 1 1
        , expectedSummaryOf 5 "punish" 0 5 5 1 5 1
        ]
    )
    report
  records <- requireArrayField "matches" report >>= mapM (requireObject "completed match")
  forM_ records $ \record -> do
    identifier <- requireIntField "match_id" record
    when (identifier `elem` nonSimulatingMatchIds) $ do
      assertField
        "against a baseline that never simulates, the fixture's run makes one call"
        "submission_simulate_calls"
        (toJSON (1 :: Int))
        record
      assertField
        "cooperate, defect, and coin_toss make no simulate calls"
        "baseline_simulate_calls"
        (toJSON (0 :: Int))
        record

-- The fixture calls simulate forever, so the submission's run goes over the
-- limit in every match. The seventy failures form one group, and no match
-- completes. The report names the run but not the limit.
testSimulationLimit :: TestContext -> IO ()
testSimulationLimit context = do
  source <- fixturePath "simulation-limit.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertMatchFailureReport "simulation_limit" result
  groups <- requireFailureGroups report
  assertEqual
    "one group holds the same failure in every match"
    [ FailureGroup
        "match"
        "simulation_limit"
        ["the submission's run started more simulate calls than the limit allows"]
        allMatchIds
    ]
    groups
  assertEmptyResults report
  assertField "no match completed" "matches" (toJSON ([] :: [Value])) report

-- When its first draw is zero, the fixture keeps an endless list alive, so its
-- run reaches the heap cap well before the match time limit. Its own run fails
-- in the matches where the seeds make that draw zero. In match 65 the punish
-- baseline simulates the fixture, which hoards inside that simulation, so the
-- baseline's run fails. Each run that failed gets its own group. The report
-- names the run but not the cap.
testMemoryLimit :: TestContext -> IO ()
testMemoryLimit context = do
  source <- fixturePath "memory-limit.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertMatchFailureReport "memory_limit" result
  let ownRunsThatHoard = filter ((== 0) . submissionFirstUniform 20) allMatchIds
  assertEqual "the seeds make the fixture's own run hoard" [29, 31] ownRunsThatHoard
  groups <- requireFailureGroups report
  assertEqual
    "one group for each run that went over the memory limit"
    [ FailureGroup
        "match"
        "memory_limit"
        ["the submission's run exceeded the memory limit"]
        ownRunsThatHoard
    , FailureGroup
        "match"
        "memory_limit"
        ["the punish baseline's run exceeded the memory limit while playing the submission"]
        [65]
    ]
    groups
  completedIds <- requireCompletedMatchIds report
  assertCompletedAreTheRest (ownRunsThatHoard ++ [65]) completedIds

-- When its first draw is zero, the fixture never finishes. The seeds make that
-- happen only in match 6, against cooperate, which never simulates, so it is
-- the fixture's own run that hangs. The matches before and after it complete.
-- The diagnostic does not state the time limit.
testMatchTimeout :: TestContext -> IO ()
testMatchTimeout context = do
  source <- fixturePath "timeout.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertMatchFailureReport "timeout" result
  let ownRunsThatHang = filter ((== 0) . submissionFirstUniform 90) allMatchIds
  assertEqual "the seeds make the fixture's own run hang" [6] ownRunsThatHang
  groups <- requireFailureGroups report
  assertEqual
    "the timed-out match"
    [FailureGroup "match" "timeout" ["baseline match exceeded the time limit"] ownRunsThatHang]
    groups
  assertTrue
    "no diagnostic states the length of the time limit"
    (not (any mentionsSeconds (concatMap groupDiagnostics groups)))
  completedIds <- requireCompletedMatchIds report
  assertCompletedAreTheRest ownRunsThatHang completedIds
  where
    mentionsSeconds text = "second" `Text.isInfixOf` Text.toLower text

-- The fixture's first draw makes it raise an error when the draw is zero and
-- call simulate forever when it is one. Its own run goes over the simulate-call
-- limit first, in match 20, so that is the report's status, although runtime
-- errors follow from match 29 on. Groups keep the order of their first failure.
-- The error in match 65 is raised inside the punish baseline's simulation of
-- the fixture, as in the memory-limit test, whose fixture makes the same draw.
testMixedFailures :: TestContext -> IO ()
testMixedFailures context = do
  source <- fixturePath "mixed-failures.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertMatchFailureReport "simulation_limit" result
  let ownRunsWithDraw draw = filter ((== draw) . submissionFirstUniform 20) allMatchIds
  assertEqual "the seeds make the fixture's own run call forever" [20, 33, 37, 47] (ownRunsWithDraw 1)
  assertEqual "the seeds make the fixture's own run raise an error" [29, 31] (ownRunsWithDraw 0)
  groups <- requireFailureGroups report
  case groups of
    [limitGroup, errorGroup] -> do
      assertEqual
        "the first group is the first failure's"
        ( FailureGroup
            "match"
            "simulation_limit"
            ["the submission's run started more simulate calls than the limit allows"]
            (ownRunsWithDraw 1)
        )
        limitGroup
      assertEqual "the second group's status" "runtime_error" (groupStatus errorGroup)
      assertTrue
        "the diagnostics include the submission's error message"
        ("osgt-baseline-runner: intentional failure on draw 0" `elem` groupDiagnostics errorGroup)
      assertEqual "matches with a runtime error" (ownRunsWithDraw 0 ++ [65]) (groupMatchIds errorGroup)
    _ -> failTest ("expected two failure groups, got " ++ show groups)
  completedIds <- requireCompletedMatchIds report
  assertCompletedAreTheRest [20, 29, 31, 33, 37, 47, 65] completedIds

testForbiddenOption :: TestContext -> [String] -> IO ()
testForbiddenOption context optionArguments = do
  source <- fixturePath "always-defect.hs"
  result <- runBaselines context Nothing source optionArguments
  report <- assertFailureReport "error" (ExitFailure 2) "infrastructure" result
  assertEmptyResults report
  assertNoField "matches" report

assertFailureReport
  :: Text
  -> ExitCode
  -> Text
  -> CommandResult
  -> IO JsonObject
assertFailureReport expectedStatus expectedExitCode expectedPhase result = do
  assertEqual "failure exit code" expectedExitCode (commandExitCode result)
  report <- requireObject "baseline report" (commandValue result)
  assertField "failure status" "status" (String expectedStatus) report
  assertField "baseline set" "baseline_set" (String "development") report
  assertField "fixed settings" "settings" expectedSettings report
  diagnostics <- requireArrayField "diagnostics" report
  assertTrue "failed baseline evaluation returned no diagnostics" (not (null diagnostics))
  failure <- requireObjectField "failure" report
  assertField "failure phase" "phase" (String expectedPhase) failure
  assertNoField "failures" report
  pure report

-- | Check a report in which every match ran and at least one failed. Its
-- status is that of the first failed match. The failures' messages are in
-- their groups, so the top-level diagnostics hold only the compiler's, which
-- are empty for these warning-free fixtures.
assertMatchFailureReport :: Text -> CommandResult -> IO JsonObject
assertMatchFailureReport expectedStatus result = do
  assertEqual "failure exit code" (ExitFailure 2) (commandExitCode result)
  report <- requireObject "baseline report" (commandValue result)
  assertField "status of the first failed match" "status" (String expectedStatus) report
  assertField "baseline set" "baseline_set" (String "development") report
  assertField "fixed settings" "settings" expectedSettings report
  assertField "compiler diagnostics" "diagnostics" (toJSON ([] :: [Text])) report
  assertNoField "failure" report
  pure report

-- | Read a report's failure groups, checking that each failed match carries
-- the baseline and repetition that the schedule gives its ID.
requireFailureGroups :: JsonObject -> IO [FailureGroup]
requireFailureGroups report = do
  entries <- requireArrayField "failures" report
  mapM readGroup entries
  where
    readGroup entry = do
      group <- requireObject "failure group" entry
      phase <- requireField "phase" group >>= requireText "phase"
      status <- requireField "status" group >>= requireText "status"
      diagnostics <- requireArrayField "diagnostics" group >>= mapM (requireText "diagnostic")
      matches <- requireArrayField "matches" group >>= mapM (requireObject "failed match")
      identifiers <- mapM requirePlannedMatch matches
      pure
        FailureGroup
          { groupPhase = phase
          , groupStatus = status
          , groupDiagnostics = diagnostics
          , groupMatchIds = identifiers
          }

requirePlannedMatch :: JsonObject -> IO Int
requirePlannedMatch match = do
  identifier <- requireIntField "match_id" match
  baseline <- scheduledBaseline identifier
  assertField "failed match baseline" "baseline" (String baseline) match
  assertField
    "failed match repetition"
    "repetition"
    (toJSON ((identifier - 1) `mod` 10 + 1))
    match
  pure identifier

-- | The development schedule gives each baseline, in registry order, a block
-- of ten match IDs.
scheduledBaseline :: Int -> IO Text
scheduledBaseline identifier =
  case drop ((identifier - 1) `div` 10) baselineOrder of
    baseline : _ | identifier >= 1 -> pure baseline
    _ -> failTest ("match ID outside the development schedule: " ++ show identifier)
  where
    baselineOrder =
      ["cooperate", "defect", "fair", "coin_toss", "epsilon_naive_fair", "exploit", "punish"]

allMatchIds :: [Int]
allMatchIds = [1 .. 70]

-- | The matches against cooperate, defect, and coin_toss, the baselines that
-- never simulate. In these the baseline never runs the submission.
nonSimulatingMatchIds :: [Int]
nonSimulatingMatchIds = [1 .. 20] ++ [31 .. 40]

requireCompletedMatchIds :: JsonObject -> IO [Int]
requireCompletedMatchIds report =
  requireArrayField "matches" report
    >>= mapM (requireObject "completed match")
    >>= mapM (requireIntField "match_id")

-- | The suite runs every match after a failure, so the completed matches are
-- exactly the ones that did not fail, in schedule order.
assertCompletedAreTheRest :: [Int] -> [Int] -> IO ()
assertCompletedAreTheRest failedIds =
  assertEqual
    "completed matches are all the matches that did not fail"
    (filter (`notElem` failedIds) allMatchIds)

-- | The development setup of the submission's final run in the given match.
-- The submission always plays as A.
submissionRunSetup :: Int -> FinalRunSetup
submissionRunSetup identifier =
  finalRunSetup
    developmentSeeds
    MatchConfig
      { matchId = MatchId (fromIntegral identifier)
      , matchSimulationDepthStopProbability = developmentSimulationDepthStopProbability
      , matchSimulateCallLimit = developmentSimulateCallLimit
      }
    BotA

-- | Whether the submission's first simulate call in its own run of the given
-- match stops.
submissionFirstCallStops :: Int -> Bool
submissionFirstCallStops identifier =
  fst (drawStop (setupStopProbability setup) (seedStopGenerator (setupStopSeed setup)))
  where
    setup = submissionRunSetup identifier

-- | The value that the first @uniform n@ call returns in the submission's own
-- run of the given match.
submissionFirstUniform :: Integer -> Int -> Integer
submissionFirstUniform n identifier =
  fst (sampleBotUniform n (seedBotGenerator (setupBotSeed (submissionRunSetup identifier))))

assertEmptyResults :: JsonObject -> IO ()
assertEmptyResults = assertField "empty results" "results" (toJSON ([] :: [Value]))

runBaselines
  :: TestContext
  -> Maybe FilePath
  -> FilePath
  -> [String]
  -> IO CommandResult
runBaselines context workingDirectory source extraArguments = do
  let process =
        (proc (osgtExecutable context) (["baselines", source] ++ extraArguments))
          { cwd = workingDirectory
          }
  (exitCode, standardOutput, standardError) <-
    readCreateProcessWithExitCode process ""
  decoded <-
    case eitherDecodeStrict' (TextEncoding.encodeUtf8 (Text.pack standardOutput)) of
      Left message ->
        failTest
          ( "osgt baselines stdout was not one JSON value: "
              ++ message
              ++ "\nstdout: "
              ++ show standardOutput
              ++ "\nstderr: "
              ++ show standardError
          )
      Right value -> pure value
  pure
    CommandResult
      { commandExitCode = exitCode
      , commandValue = decoded
      }

requireObject :: String -> Value -> IO JsonObject
requireObject _ (Object values) =
  pure
    ( Map.fromList
        [ (Key.toText key, value)
        | (key, value) <- KeyMap.toList values
        ]
    )
requireObject label _ = failTest (label ++ " was not a JSON object")

requireObjectField :: Text -> JsonObject -> IO JsonObject
requireObjectField key values = requireField key values >>= requireObject (Text.unpack key)

requireArrayField :: Text -> JsonObject -> IO [Value]
requireArrayField key values = do
  value <- requireField key values
  case value of
    Array entries -> pure (toList entries)
    _ -> failTest (Text.unpack key ++ " was not a JSON array")

requireField :: Text -> JsonObject -> IO Value
requireField key values =
  case Map.lookup key values of
    Nothing -> failTest ("JSON object omitted " ++ Text.unpack key)
    Just value -> pure value

requireIntField :: Text -> JsonObject -> IO Int
requireIntField key values = do
  value <- requireField key values
  case fromJSON value of
    Success number -> pure number
    Error message -> failTest (Text.unpack key ++ " was not an integer: " ++ message)

requireText :: String -> Value -> IO Text
requireText _ (String text) = pure text
requireText label _ = failTest (label ++ " was not a JSON string")

assertField :: String -> Text -> Value -> JsonObject -> IO ()
assertField label key expected values = do
  actual <- requireField key values
  assertEqual label expected actual

assertNoField :: Text -> JsonObject -> IO ()
assertNoField key values =
  assertTrue
    ("JSON object unexpectedly included " ++ Text.unpack key)
    (Map.notMember key values)

fixturePath :: FilePath -> IO FilePath
fixturePath fixture =
  getDataFileName ("test" </> "submission-benchmarks" </> "fixtures" </> fixture)

requireExecutable :: String -> IO FilePath
requireExecutable executableName = do
  found <- findExecutable executableName
  case found of
    Nothing -> failTest ("could not find build tool on PATH: " ++ executableName)
    Just path -> makeAbsolute path

runNamed :: String -> IO () -> IO ()
runNamed name action = do
  putStrLn ("[baselines] " ++ name)
  outcome <- try action
  case outcome of
    Left exception ->
      throwIO . userError $
        name
          ++ ": "
          ++ displayException (exception :: SomeException)
    Right () -> pure ()

assertTrue :: String -> Bool -> IO ()
assertTrue message condition = unless condition (failTest message)

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) . failTest $
    label ++ ": expected " ++ show expected ++ ", got " ++ show actual

failTest :: String -> IO value
failTest = ioError . userError
