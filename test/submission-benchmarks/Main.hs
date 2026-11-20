{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Exception
  ( SomeException
  , displayException
  , throwIO
  , try
  )
import Control.Monad (forM_, unless)
import Data.Aeson
  ( Value (Array, Object, String)
  , eitherDecodeStrict'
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
  runNamed "stops after the first runtime failure" $
    testRuntimeFailure context
  runNamed "stops at the first run over the simulate-call limit" $
    testSimulationLimit context
  runNamed "stops at the first run over the memory limit" $
    testMemoryLimit context
  runNamed "times out the first non-terminating match" $
    testMatchTimeout context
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
    , "baseline_set" .= ("development-v6" :: String)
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
           , expectedSummary "budget_burner" 0 10 10 1 10 1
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

-- The fixture makes one simulate call and throws when it stops, so it fails
-- at the first match whose first stop decision for the submission's position
-- is a stop. With p = 1/5 that is match 15, the fifth against defect (the
-- Python reference agrees); the ten matches against cooperate and the first
-- four against defect complete, and the submission defects in all of them.
testRuntimeFailure :: TestContext -> IO ()
testRuntimeFailure context = do
  source <- fixturePath "runtime-error-when-stopped.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "runtime_error" (ExitFailure 2) "match" result
  failure <- requireObjectField "failure" report
  assertFields
    "runtime failure context"
    [ ("baseline", String "defect")
    , ("repetition", toJSON (5 :: Int))
    , ("match_id", toJSON (15 :: Int))
    ]
    failure
  assertField
    "partial baseline summaries"
    "results"
    ( toJSON
        [ expectedSummaryOf 10 "cooperate" 10 0 30 3 0 0
        , expectedSummaryOf 4 "defect" 0 4 4 1 4 1
        ]
    )
    report
  matches <- requireArrayField "matches" report
  assertEqual "completed match count before runtime failure" 14 (length matches)
  matchObjects <- mapM (requireObject "completed match") matches
  completedMatchIds <- mapM (requireField "match_id") matchObjects
  assertEqual
    "completed match IDs before runtime failure"
    (map toJSON [1 .. 14 :: Int])
    completedMatchIds
  forM_ matchObjects $ \record -> do
    assertField
      "the fixture's run makes one simulate call"
      "submission_simulate_calls"
      (toJSON (1 :: Int))
      record
    assertField
      "cooperate and defect make no simulate calls"
      "baseline_simulate_calls"
      (toJSON (0 :: Int))
      record

-- The fixture calls simulate forever, so the submission's run in the first
-- match reaches the limit, and no match completes. The report names the run
-- but not the limit.
testSimulationLimit :: TestContext -> IO ()
testSimulationLimit context = do
  source <- fixturePath "simulation-limit.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "simulation_limit" (ExitFailure 2) "match" result
  failure <- requireObjectField "failure" report
  assertFields
    "simulate-call limit context"
    [ ("baseline", String "cooperate")
    , ("repetition", toJSON (1 :: Int))
    , ("match_id", toJSON (1 :: Int))
    ]
    failure
  assertField
    "the diagnostic names the run that went over the limit"
    "diagnostics"
    (toJSON ["the submission's run started more simulate calls than the limit allows" :: Text])
    report
  assertEmptyResults report
  assertField "no match completed" "matches" (toJSON ([] :: [Value])) report

-- The fixture keeps an endless list alive, so the submission's run in the
-- first match reaches the heap cap well before the match time limit. The
-- report names the run but not the cap.
testMemoryLimit :: TestContext -> IO ()
testMemoryLimit context = do
  source <- fixturePath "memory-limit.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "memory_limit" (ExitFailure 2) "match" result
  failure <- requireObjectField "failure" report
  assertFields
    "memory limit context"
    [ ("baseline", String "cooperate")
    , ("repetition", toJSON (1 :: Int))
    , ("match_id", toJSON (1 :: Int))
    ]
    failure
  assertField
    "the diagnostic names the run that went over the limit"
    "diagnostics"
    (toJSON ["the submission's run exceeded the memory limit" :: Text])
    report
  assertEmptyResults report
  assertField "no match completed" "matches" (toJSON ([] :: [Value])) report

testMatchTimeout :: TestContext -> IO ()
testMatchTimeout context = do
  source <- fixturePath "timeout.hs"
  result <- runBaselines context Nothing source ["--include-matches"]
  report <- assertFailureReport "timeout" (ExitFailure 2) "match" result
  failure <- requireObjectField "failure" report
  assertFields
    "timeout context"
    [ ("baseline", String "cooperate")
    , ("repetition", toJSON (1 :: Int))
    , ("match_id", toJSON (1 :: Int))
    ]
    failure
  assertEmptyResults report
  assertField "completed timeout matches" "matches" (toJSON ([] :: [Value])) report
  diagnostics <- requireArrayField "diagnostics" report
  assertTrue
    "the timeout diagnostic is reported"
    (String "baseline match exceeded the time limit" `elem` diagnostics)
  assertTrue
    "no diagnostic states the length of the time limit"
    (not (any mentionsSeconds diagnostics))
  where
    mentionsSeconds (String text) = "second" `Text.isInfixOf` Text.toLower text
    mentionsSeconds _ = False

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
  assertField "baseline set" "baseline_set" (String "development-v6") report
  assertField "fixed settings" "settings" expectedSettings report
  diagnostics <- requireArrayField "diagnostics" report
  assertTrue "failed baseline evaluation returned no diagnostics" (not (null diagnostics))
  failure <- requireObjectField "failure" report
  assertField "failure phase" "phase" (String expectedPhase) failure
  pure report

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

assertFields :: String -> [(Text, Value)] -> JsonObject -> IO ()
assertFields label expected values =
  forM_ expected $ \(key, expectedValue) ->
    assertField (label ++ " " ++ Text.unpack key) key expectedValue values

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
