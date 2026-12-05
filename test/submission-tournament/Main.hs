{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import BotRandomness (drawStop, seedStopGenerator)
import Control.Exception
  ( SomeException
  , displayException
  , throwIO
  , try
  )
import Control.Monad (forM_, unless, when)
import Data.Aeson
  ( Value (Array, Bool, Null, Object, String)
  , eitherDecodeStrict'
  , encode
  , object
  , toJSON
  , withObject
  , (.:)
  , (.=)
  )
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (Parser, parseEither)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import qualified Data.ByteString.Lazy as LBS
import Data.Char (toLower)
import Data.Foldable (toList)
import Data.List (isInfixOf, tails)
import qualified Data.Map.Strict as Map
import Data.Ratio ((%))
import DevelopmentSuite
  ( developmentSeeds
  , developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import Match
  ( BotPosition (BotA, BotB)
  , FinalRunSetup (..)
  , MatchConfig (..)
  , MatchId (..)
  , MatchKey (..)
  , TournamentMatchConfig (..)
  , TournamentSeeding (IndependentSeeds, SharedSeeds)
  , TournamentSeeds (..)
  , finalRunSetup
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , tournamentRunSetup
  )
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Paths_osgt_tournament (getDataFileName)
import System.Directory
  ( createDirectory
  , doesFileExist
  , findExecutable
  , listDirectory
  , makeAbsolute
  )
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitFailure)
import System.FilePath ((</>))
import System.IO (hPutStrLn, stderr)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (proc, readCreateProcessWithExitCode)

data TestContext = TestContext
  { osgtExecutable :: FilePath
  }

data CommandResult = CommandResult
  { commandExitCode :: ExitCode
  , commandReport :: Value
  , commandStandardOutput :: String
  , commandStandardError :: String
  }

-- | One line of matches.jsonl, minus fields that need no checking.
data MatchRow = MatchRow
  { rowMatchId :: Int
  , rowRepetition :: Int
  , rowStrategyA :: Text
  , rowStrategyB :: Text
  , rowStatusA :: Text
  , rowStatusB :: Text
  , rowActionA :: Maybe Text
  , rowActionB :: Maybe Text
  , rowScoredA :: Text
  , rowScoredB :: Text
  , rowPayoffA :: Int
  , rowPayoffB :: Int
  , rowSimulateCallsA :: Maybe Int
  , rowSimulateCallsB :: Maybe Int
  , rowDetailA :: Maybe Text
  , rowDetailB :: Maybe Text
  , rowRuntimeA :: Integer
  , rowRuntimeB :: Integer
  }
  deriving (Eq, Show)

-- These public values exist only for tests. A real tournament generates new
-- secret seeds. Their distinct patterns make leak checks unambiguous.
depthSeedHex :: String
depthSeedHex = concat (replicate 4 "0f1e2d3c4b5a6978")

botSeedHex :: String
botSeedHex = concat (replicate 4 "8796a5b4c3d2e1f0")

main :: IO ()
main = do
  outcome <- try runAllTests
  case outcome of
    Left exception -> do
      hPutStrLn stderr ("Tournament tests failed: " ++ displayException (exception :: SomeException))
      exitFailure
    Right () -> putStrLn "All tournament tests passed."

runAllTests :: IO ()
runAllTests = do
  executable <- requireExecutable "osgt"
  let context = TestContext {osgtExecutable = executable}
  runNamed "plays a round-robin and scores failed runs as defection" $
    testRoundRobin context
  runNamed "adds the development baselines after the strategies" $
    testBaselines context
  runNamed "with shared seeds, groups entrants that play in exactly the same way" $
    testSharedSeeds context
  runNamed "times out a non-terminating run without stopping the match" $
    testTimeout context
  runNamed "ends a run over the simulate-call limit and scores it as defection" $
    testSimulationLimit context
  runNamed "ends a run over the memory limit and scores it as defection" $
    testMemoryLimit context
  runNamed "stops before any match when a strategy does not compile" $
    testCompileFailure context
  runNamed "rejects invalid inputs before compiling" $
    testInvalidInputs context
  runNamed "match: plays ten development matches and repeats them exactly" $
    testHeadToHead context
  runNamed "match: scores failed runs as defection without the opponent's text" $
    testHeadToHeadFailures context
  runNamed "match: keeps the submission's own exception text" $
    testHeadToHeadSubmissionError context
  runNamed "match: plays nothing when a strategy does not compile" $
    testHeadToHeadCompileFailure context
  runNamed "match: rejects invalid arguments" $
    testHeadToHeadArguments context

roundRobinStrategies :: [(Text, FilePath)]
roundRobinStrategies =
  [ ("cooperate", "cooperate.hs")
  , ("defect", "defect.hs")
  , ("fair", "fair.hs")
  , ("raise-error", "raise-error.hs")
  ]

-- | Three repetitions, because under the test seeds the fair fixture's run
-- against defect stops at its first call only in the third (see
-- 'stopProbabilityText').
testRoundRobin :: TestContext -> IO ()
testRoundRobin context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    configPath <- writeConfig directory "config.json" 3 True 5 roundRobinStrategies
    seedsPath <- writeSeeds directory
    let outputDirectory = directory </> "first run"
    result <- runTournament context configPath seedsPath outputDirectory
    assertEqual "round-robin exit code" ExitSuccess (commandExitCode result)
    report <- requireObject "report" (commandReport result)
    assertField "status" "status" (String "ok") report
    assertField "planned matches" "planned_matches" (toNumber 30) report
    assertField "completed matches" "completed_matches" (toNumber 30) report
    summaryBytes <- BS.readFile (outputDirectory </> "summary.json")
    summary <- decodeValue "summary.json" summaryBytes
    assertEqual "summary.json repeats the printed report" (commandReport result) summary

    settings <- requireField "settings" report >>= requireObject "settings"
    assertField "shared_seeds setting" "shared_seeds" (toJSON False) settings
    assertTrue "no grouping without shared seeds" (Map.notMember "identical_play_groups" report)
    checkCodeVersion report

    plannedLines <- readJsonLines (outputDirectory </> "match-list.jsonl")
    assertEqual "match list length" 30 (length plannedLines)
    rows <- readMatchRows outputDirectory
    assertEqual "match IDs" [1 .. 30] (map rowMatchId rows)
    forM_ rows checkRowConsistency
    forM_ rows (checkFixtureBehavior IndependentSeeds id)
    let fairOutcomes = concatMap fairRuns rows
    assertTrue
      "some fair run against defect cooperates because its call stopped"
      (("defect", "ok", Just "cooperate") `elem` fairOutcomes)
    assertTrue
      "some fair run against defect copies the defection"
      (("defect", "ok", Just "defect") `elem` fairOutcomes)
    assertTrue
      "some fair run reaches the failing bot"
      (("raise-error", "error", Nothing) `elem` fairOutcomes)

    results <- requireArrayField "results" report
    assertEqual "one result per strategy" 4 (length results)
    forM_ results $ \resultValue -> do
      result' <- requireObject "strategy result" resultValue
      identifierValue <- requireField "id" result'
      identifier <-
        case identifierValue of
          String text -> pure text
          _ -> failTest "strategy result id was not a string"
      assertField (Text.unpack identifier ++ " matches") "matches" (toNumber 12) result'
      assertField (Text.unpack identifier ++ " runs") "runs" (toNumber 15) result'
      assertField
        (Text.unpack identifier ++ " total payoff")
        "total_payoff"
        (toNumber (expectedTotal identifier rows))
        result'

    outputFiles <- listDirectory outputDirectory
    assertEqual
      "output files"
      ["match-list.jsonl", "matches.jsonl", "summary.json"]
      (Set.toList (Set.fromList outputFiles))
    forM_ outputFiles $ \file -> do
      contents <- BS.readFile (outputDirectory </> file)
      assertNoSeeds ("output file " ++ file) contents
    assertNoSeeds "stdout" (BS8.pack (commandStandardOutput result))
    assertNoSeeds "stderr" (BS8.pack (commandStandardError result))

    repeated <- runTournament context configPath seedsPath (directory </> "second run")
    assertEqual "repeated exit code" ExitSuccess (commandExitCode repeated)
    repeatedRows <- readMatchRows (directory </> "second run")
    assertEqual
      "the same seeds and configuration repeat every match"
      (map withoutRuntime rows)
      (map withoutRuntime repeatedRows)

    -- A match's seeds come from its entrants' IDs and its repetition, so
    -- listing the strategies in reverse renumbers the matches and swaps
    -- positions but changes no run.
    reversedConfig <-
      writeConfig directory "reversed.json" 3 True 5 (reverse roundRobinStrategies)
    reversed <- runTournament context reversedConfig seedsPath (directory </> "reversed run")
    assertEqual "reversed exit code" ExitSuccess (commandExitCode reversed)
    reversedRows <- readMatchRows (directory </> "reversed run")
    assertTrue
      "the reversed configuration puts some pair the other way round"
      ( any
          (\row -> (rowStrategyA row, rowStrategyB row) == ("defect", "cooperate"))
          reversedRows
      )
    assertEqual
      "listing the strategies in another order changes no run"
      (runsByEntrants rows)
      (runsByEntrants reversedRows)

-- | With @include_baselines@, the seven development baselines enter after the
-- strategies. The strategies' own matches come first with the same IDs, and
-- their entrants' IDs give them the same seeds, so they repeat the tournament
-- without baselines exactly; every match that involves a baseline follows.
testBaselines :: TestContext -> IO ()
testBaselines context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    let strategies = [("cooperate", "cooperate.hs"), ("fair", "fair.hs")]
        entrants = map fst strategies ++ baselineIds
    seedsPath <- writeSeeds directory
    withoutConfig <- writeConfigWithBaselines False directory "without.json" 2 False 5 strategies
    withConfig <- writeConfigWithBaselines True directory "with.json" 2 False 5 strategies
    withoutResult <- runTournament context withoutConfig seedsPath (directory </> "without")
    assertEqual "exit code without baselines" ExitSuccess (commandExitCode withoutResult)
    result <- runTournament context withConfig seedsPath (directory </> "with")
    assertEqual "exit code with baselines" ExitSuccess (commandExitCode result)

    report <- requireObject "report" (commandReport result)
    -- Two strategies and seven baselines make 36 pairs, each played twice.
    assertField "planned matches" "planned_matches" (toNumber 72) report
    assertField "completed matches" "completed_matches" (toNumber 72) report
    assertField "baseline IDs" "baselines" (toJSON baselineIds) report
    settings <- requireField "settings" report >>= requireObject "settings"
    assertField "include_baselines setting" "include_baselines" (toJSON True) settings
    compiled <- requireArrayField "strategies" report
    assertEqual "only the configured strategies are compiled" 2 (length compiled)

    rows <- readMatchRows (directory </> "with")
    assertEqual "match IDs" [1 .. 72] (map rowMatchId rows)
    let pairsInOrder =
          [("cooperate", "fair")]
            ++ [(strategy, baseline) | strategy <- map fst strategies, baseline <- baselineIds]
            ++ [(earlier, later) | earlier : rest <- tails baselineIds, later <- rest]
    assertEqual
      "the strategies' pair first, then every pair with a baseline"
      (concatMap (replicate 2) pairsInOrder)
      [(rowStrategyA row, rowStrategyB row) | row <- rows]
    forM_ rows $ \row -> do
      checkRowConsistency row
      assertEqual
        ("match " ++ show (rowMatchId row) ++ " statuses")
        ("ok", "ok")
        (rowStatusA row, rowStatusB row)
      checkUnconditional row (rowStrategyA row) (rowActionA row) (rowSimulateCallsA row)
      checkUnconditional row (rowStrategyB row) (rowActionB row) (rowSimulateCallsB row)

    withoutRows <- readMatchRows (directory </> "without")
    assertEqual "matches without baselines" 2 (length withoutRows)
    assertEqual
      "the strategies' matches repeat the tournament without baselines"
      (map withoutRuntime withoutRows)
      (map withoutRuntime (take (length withoutRows) rows))

    results <- requireArrayField "results" report >>= mapM (requireObject "result")
    resultIds <- mapM (requireField "id") results
    assertEqual "one result per entrant, baselines last" (map toJSON entrants) resultIds
    forM_ (zip entrants results) $ \(identifier, entrantResult) ->
      assertField
        (Text.unpack identifier ++ " total payoff")
        "total_payoff"
        (toNumber (expectedTotal identifier rows))
        entrantResult
  where
    -- The unconditional bots, fixture or baseline, never simulate.
    checkUnconditional row entrant action calls
      | entrant `elem` ["cooperate", "baseline-cooperate"] =
          assertEqual (label row entrant) (Just "cooperate", Just 0) (action, calls)
      | entrant == "baseline-defect" =
          assertEqual (label row entrant) (Just "defect", Just 0) (action, calls)
      | otherwise = pure ()
    label row entrant = "match " ++ show (rowMatchId row) ++ " " ++ Text.unpack entrant

-- | With @shared_seeds@, every run of a repetition gets the same seeds. The
-- fair fixture, listed twice under different IDs, then plays exactly like
-- itself, so the summary groups the two IDs, and no other entrant joins them.
-- Each fair run's first stop follows the repetition's shared seed, whatever
-- the opponent or position. Without shared seeds the summary has no groups.
testSharedSeeds :: TestContext -> IO ()
testSharedSeeds context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    let strategies =
          [ ("fair", "fair.hs")
          , ("cooperate", "cooperate.hs")
          , ("fair-copy", "fair.hs")
          , ("defect", "defect.hs")
          ]
    seedsPath <- writeSeeds directory
    sharedConfig <- writeConfigWith False True directory "shared.json" 3 False 5 strategies
    result <- runTournament context sharedConfig seedsPath (directory </> "shared")
    assertEqual "shared seeds exit code" ExitSuccess (commandExitCode result)
    report <- requireObject "report" (commandReport result)
    settings <- requireField "settings" report >>= requireObject "settings"
    assertField "shared_seeds setting" "shared_seeds" (toJSON True) settings
    assertField
      "the two copies form the only group"
      "identical_play_groups"
      (toJSON [["fair", "fair-copy" :: Text]])
      report
    rows <- readMatchRows (directory </> "shared")
    assertEqual "matches" 18 (length rows)
    forM_ rows $ \row -> do
      checkRowConsistency row
      checkFixtureBehavior SharedSeeds fixtureOf row
    let copiesAgainstEachOther =
          [row | row <- rows, (rowStrategyA row, rowStrategyB row) == ("fair", "fair-copy")]
    assertEqual "the copies played three times" 3 (length copiesAgainstEachOther)
    forM_ copiesAgainstEachOther $ \row ->
      assertEqual
        ("match " ++ show (rowMatchId row) ++ ": both copies' runs")
        (rowStatusA row, rowActionA row, rowSimulateCallsA row)
        (rowStatusB row, rowActionB row, rowSimulateCallsB row)

    independentConfig <-
      writeConfigWith False False directory "independent.json" 3 False 5 strategies
    independent <- runTournament context independentConfig seedsPath (directory </> "independent")
    assertEqual "independent seeds exit code" ExitSuccess (commandExitCode independent)
    independentReport <- requireObject "independent report" (commandReport independent)
    assertTrue
      "no groups without shared seeds"
      (Map.notMember "identical_play_groups" independentReport)
  where
    fixtureOf "fair-copy" = "fair"
    fixtureOf identifier = identifier

-- | The development baselines' tournament IDs, in their runner order.
baselineIds :: [Text]
baselineIds =
  [ "baseline-cooperate"
  , "baseline-defect"
  , "baseline-fair"
  , "baseline-coin_toss"
  , "baseline-epsilon_naive_fair"
  , "baseline-exploit"
  , "baseline-punish"
  ]

-- | Each row's scored actions and payoffs follow from its run statuses, and a
-- simulate-call count is present exactly for runs whose child reported one.
checkRowConsistency :: MatchRow -> IO ()
checkRowConsistency row = do
  checkRun "A" (rowStatusA row) (rowActionA row) (rowScoredA row) (rowSimulateCallsA row) (rowDetailA row)
  checkRun "B" (rowStatusB row) (rowActionB row) (rowScoredB row) (rowSimulateCallsB row) (rowDetailB row)
  assertEqual
    ("payoffs of match " ++ show (rowMatchId row))
    (prisonersDilemma (rowScoredA row) (rowScoredB row))
    (rowPayoffA row, rowPayoffB row)
  where
    checkRun position status action scored calls detail =
      case status of
        "ok" -> do
          assertEqual (label position "scored action") action (Just scored)
          assertEqual (label position "failure detail") Nothing detail
          assertTrue
            (label position "reports its simulate calls")
            (maybe False (<= simulateCallLimit) calls)
        "error" -> do
          assertEqual (label position "action") Nothing action
          assertEqual (label position "scored action") "defect" scored
          assertEqual (label position "simulate calls") Nothing calls
          case detail of
            Just message ->
              assertTrue
                (label position "message is one line")
                (not (Text.any (`elem` ['\n', '\r']) message))
            Nothing -> failTest (label position "error without detail")
        "simulation_limit" -> do
          assertEqual (label position "action") Nothing action
          assertEqual (label position "scored action") "defect" scored
          assertEqual (label position "simulate calls") (Just (simulateCallLimit + 1)) calls
          assertEqual (label position "failure detail") Nothing detail
        "memory_limit" -> do
          assertEqual (label position "action") Nothing action
          assertEqual (label position "scored action") "defect" scored
          assertEqual (label position "simulate calls") Nothing calls
          assertEqual (label position "failure detail") Nothing detail
        other -> failTest (label position ("unexpected status " ++ Text.unpack other))
    label position text =
      "match " ++ show (rowMatchId row) ++ " run " ++ position ++ " " ++ text

-- | The fixtures' known behavior. The fair bot makes one simulate call. When
-- that call stops, the bot cooperates; otherwise its run fails exactly when it
-- reaches the failing bot through the simulation. The expected stop is
-- computed from the seeds file under the given seeding rule, so the check also
-- confirms that the parent sends each child its own run's stop seed.
-- @fixtureOf@ names the fixture behind each entrant ID.
checkFixtureBehavior :: TournamentSeeding -> (Text -> Text) -> MatchRow -> IO ()
checkFixtureBehavior seeding fixtureOf row = do
  checkSide BotA (rowStrategyA row) (rowStrategyB row) (rowStatusA row) (rowActionA row) (rowSimulateCallsA row) (rowDetailA row)
  checkSide BotB (rowStrategyB row) (rowStrategyA row) (rowStatusB row) (rowActionB row) (rowSimulateCallsB row) (rowDetailB row)
  where
    label strategy = "match " ++ show (rowMatchId row) ++ " " ++ Text.unpack strategy
    expectRun strategy expected actual = assertEqual (label strategy) expected actual
    checkSide position strategy opponent status action calls detail =
      case fixtureOf strategy of
        "cooperate" -> expectRun strategy ("ok", Just "cooperate", Just 0) (status, action, calls)
        "defect" -> expectRun strategy ("ok", Just "defect", Just 0) (status, action, calls)
        "raise-error" -> do
          expectRun strategy ("error", Nothing) (status, action)
          assertTrue
            (label strategy ++ " records the exception text")
            (maybe False ("deliberate failure second line" `Text.isInfixOf`) detail)
        "fair"
          | firstCallStops seeding row position ->
              expectRun strategy ("ok", Just "cooperate", Just 1) (status, action, calls)
          | fixtureOf opponent == "raise-error" -> expectRun strategy ("error", Nothing) (status, action)
          | fixtureOf opponent == "defect" ->
              expectRun strategy ("ok", Just "defect", Just 1) (status, action, calls)
          | otherwise -> expectRun strategy ("ok", Just "cooperate") (status, action)
        _ -> failTest ("unexpected strategy " ++ Text.unpack strategy)

-- | Each run in a set of rows, keyed by its acting entrant, its opponent, and
-- its repetition, with its status, returned action, and simulate calls. The
-- two runs of a match against its own copy share a key and keep their
-- position order. Failure text is left out: an exception's text names the
-- package unit of the strategy that raised it, which follows the
-- configuration's order.
runsByEntrants :: [MatchRow] -> Map.Map (Text, Text, Int) [(Text, Maybe Text, Maybe Int)]
runsByEntrants rows =
  Map.fromListWith
    (flip (++))
    ( concat
        [ [ ((rowStrategyA row, rowStrategyB row, rowRepetition row), [(rowStatusA row, rowActionA row, rowSimulateCallsA row)])
          , ((rowStrategyB row, rowStrategyA row, rowRepetition row), [(rowStatusB row, rowActionB row, rowSimulateCallsB row)])
          ]
        | row <- rows
        ]
    )

-- | The summary names the code that ran: a 40-digit commit and whether
-- tracked files had changes, or null when git could not say.
checkCodeVersion :: Map.Map Text Value -> IO ()
checkCodeVersion report = do
  value <- requireField "code_version" report
  case value of
    Null -> pure ()
    _ -> do
      version <- requireObject "code_version" value
      commit <- requireField "git_commit" version
      case commit of
        String text ->
          assertTrue
            "the commit is 40 hexadecimal digits"
            (Text.length text == 40 && Text.all (`elem` ("0123456789abcdef" :: String)) text)
        _ -> failTest "git_commit was not a string"
      changes <- requireField "uncommitted_changes" version
      case changes of
        Bool _ -> pure ()
        _ -> failTest "uncommitted_changes was not a boolean"

-- | Each run of the fair fixture in a row: its opponent, status, and action.
fairRuns :: MatchRow -> [(Text, Text, Maybe Text)]
fairRuns row =
  [(rowStrategyB row, rowStatusA row, rowActionA row) | rowStrategyA row == "fair"]
    ++ [(rowStrategyA row, rowStatusB row, rowActionB row) | rowStrategyB row == "fair"]

-- | Recompute a strategy's total from the rows: its payoff in each match, with
-- the mean of both positions when it played its own copy.
expectedTotal :: Text -> [MatchRow] -> Double
expectedTotal strategy rows = sum (map contribution rows)
  where
    contribution row
      | rowStrategyA row == strategy && rowStrategyB row == strategy =
          fromIntegral (rowPayoffA row + rowPayoffB row) / 2
      | rowStrategyA row == strategy = fromIntegral (rowPayoffA row)
      | rowStrategyB row == strategy = fromIntegral (rowPayoffB row)
      | otherwise = 0

testTimeout :: TestContext -> IO ()
testTimeout context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    configPath <-
      writeConfig directory "config.json" 1 False 1 [("spin", "spin.hs"), ("cooperate", "cooperate.hs")]
    seedsPath <- writeSeeds directory
    let outputDirectory = directory </> "output"
    result <- runTournament context configPath seedsPath outputDirectory
    assertEqual "timeout tournament exit code" ExitSuccess (commandExitCode result)
    rows <- readMatchRows outputDirectory
    case rows of
      [row] -> do
        assertEqual "timed-out run" ("timeout", Nothing, "defect") (rowStatusA row, rowActionA row, rowScoredA row)
        assertTrue "the timed-out run lasted at least the limit" (rowRuntimeA row >= 1000)
        assertEqual "the other run still played" ("ok", Just "cooperate") (rowStatusB row, rowActionB row)
        assertEqual "timeout payoffs" (3, 0) (rowPayoffA row, rowPayoffB row)
      _ -> failTest ("expected one match, got " ++ show (length rows))

-- | The fixture calls simulate forever. Its run ends at the limit, well
-- before the five-second wall-clock limit, and scores like defection; the
-- other run still plays.
testSimulationLimit :: TestContext -> IO ()
testSimulationLimit context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    configPath <-
      writeConfig
        directory
        "config.json"
        1
        False
        5
        [("loop", "simulation-limit.hs"), ("cooperate", "cooperate.hs")]
    seedsPath <- writeSeeds directory
    let outputDirectory = directory </> "output"
    result <- runTournament context configPath seedsPath outputDirectory
    assertEqual "simulate-call limit tournament exit code" ExitSuccess (commandExitCode result)
    rows <- readMatchRows outputDirectory
    case rows of
      [row] -> do
        checkRowConsistency row
        assertEqual
          "the run that kept simulating"
          ("simulation_limit", Nothing, "defect", Just (simulateCallLimit + 1))
          (rowStatusA row, rowActionA row, rowScoredA row, rowSimulateCallsA row)
        assertTrue "the limit ended the run before the clock" (rowRuntimeA row < 5000)
        assertEqual
          "the other run still played"
          ("ok", Just "cooperate", Just 0)
          (rowStatusB row, rowActionB row, rowSimulateCallsB row)
        assertEqual "simulate-call limit payoffs" (3, 0) (rowPayoffA row, rowPayoffB row)
      _ -> failTest ("expected one match, got " ++ show (length rows))
    report <- requireObject "report" (commandReport result)
    results <- requireArrayField "results" report
    case results of
      loopResult : _ -> do
        loopObject <- requireObject "loop result" loopResult
        outcomes <- requireField "runs_by_outcome" loopObject >>= requireObject "runs by outcome"
        assertField "runs over the limit" "simulation_limit" (toNumber 1) outcomes
      [] -> failTest "the summary has no strategy results"

-- | The fixture keeps an endless list alive. Its run reaches the heap cap
-- well before the five-second wall-clock limit and scores like defection; the
-- other run still plays.
testMemoryLimit :: TestContext -> IO ()
testMemoryLimit context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    configPath <-
      writeConfig
        directory
        "config.json"
        1
        False
        5
        [("hoard", "memory-limit.hs"), ("cooperate", "cooperate.hs")]
    seedsPath <- writeSeeds directory
    let outputDirectory = directory </> "output"
    result <- runTournament context configPath seedsPath outputDirectory
    assertEqual "memory limit tournament exit code" ExitSuccess (commandExitCode result)
    rows <- readMatchRows outputDirectory
    case rows of
      [row] -> do
        checkRowConsistency row
        assertEqual
          "the run that kept its memory"
          ("memory_limit", Nothing, "defect", Nothing)
          (rowStatusA row, rowActionA row, rowScoredA row, rowSimulateCallsA row)
        assertTrue "the memory limit ended the run before the clock" (rowRuntimeA row < 5000)
        assertEqual
          "the other run still played"
          ("ok", Just "cooperate", Just 0)
          (rowStatusB row, rowActionB row, rowSimulateCallsB row)
        assertEqual "memory limit payoffs" (3, 0) (rowPayoffA row, rowPayoffB row)
      _ -> failTest ("expected one match, got " ++ show (length rows))
    report <- requireObject "report" (commandReport result)
    results <- requireArrayField "results" report
    case results of
      hoardResult : _ -> do
        hoardObject <- requireObject "hoard result" hoardResult
        outcomes <- requireField "runs_by_outcome" hoardObject >>= requireObject "runs by outcome"
        assertField "runs over the memory limit" "memory_limit" (toNumber 1) outcomes
      [] -> failTest "the summary has no strategy results"

testCompileFailure :: TestContext -> IO ()
testCompileFailure context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    configPath <-
      writeConfig
        directory
        "config.json"
        1
        True
        5
        [("cooperate", "cooperate.hs"), ("wrong-type", "reject-wrong-type.hs")]
    seedsPath <- writeSeeds directory
    let outputDirectory = directory </> "output"
    result <- runTournament context configPath seedsPath outputDirectory
    assertEqual "compile failure exit code" (ExitFailure 1) (commandExitCode result)
    report <- requireObject "report" (commandReport result)
    assertField "status" "status" (String "compile_error") report
    failure <- requireField "failure" report >>= requireObject "failure"
    assertField "failure phase" "phase" (String "compile") failure
    assertField "completed matches" "completed_matches" (toNumber 0) report
    strategies <- requireArrayField "strategies" report >>= mapM (requireObject "strategy")
    assertEqual
      "compile statuses"
      [String "accepted", String "rejected"]
      [status | strategy <- strategies, Just status <- [Map.lookup "compile_status" strategy]]
    matchListExists <- doesFileExist (outputDirectory </> "match-list.jsonl")
    matchesExist <- doesFileExist (outputDirectory </> "matches.jsonl")
    summaryExists <- doesFileExist (outputDirectory </> "summary.json")
    assertEqual "written files" (True, False, True) (matchListExists, matchesExist, summaryExists)

testInvalidInputs :: TestContext -> IO ()
testInvalidInputs context =
  withSystemTempDirectory "osgt-tournament-test" $ \directory -> do
    seedsPath <- writeSeeds directory
    validConfig <- writeConfig directory "valid.json" 1 True 5 [("cooperate", "cooperate.hs")]
    duplicateIds <-
      writeConfig directory "duplicates.json" 1 True 5 [("same", "cooperate.hs"), ("same", "defect.hs")]
    expectFailure "duplicate strategy IDs" "configuration" =<<
      runTournament context duplicateIds seedsPath (directory </> "out-duplicates")

    unknownField <- writeRawConfig directory "unknown.json" (configWithExtraField "repetitions" (toNumber 3))
    expectFailure "unknown configuration field" "configuration" =<<
      runTournament context unknownField seedsPath (directory </> "out-unknown")

    decimalProbability <-
      writeRawConfig directory "decimal.json" (configWithProbability "0.5")
    expectFailure "decimal stop probability" "configuration" =<<
      runTournament context decimalProbability seedsPath (directory </> "out-decimal")

    zeroLimit <-
      writeRawConfig directory "zero-limit.json" (configWithCallLimit 0)
    expectFailure "zero simulate-call limit" "configuration" =<<
      runTournament context zeroLimit seedsPath (directory </> "out-zero-limit")

    tinyMemory <-
      writeRawConfig directory "tiny-memory.json" (configWithMemoryLimit 16)
    expectFailure "too small a memory limit" "configuration" =<<
      runTournament context tinyMemory seedsPath (directory </> "out-tiny-memory")

    missingBaselines <-
      writeRawConfig
        directory
        "no-baselines-field.json"
        (withoutField "include_baselines" (baseConfig [("repetitions_per_pair", toNumber 1)]))
    expectFailure "missing include_baselines" "configuration" =<<
      runTournament context missingBaselines seedsPath (directory </> "out-no-baselines-field")

    missingSharedSeeds <-
      writeRawConfig
        directory
        "no-shared-seeds-field.json"
        (withoutField "shared_seeds" (baseConfig [("repetitions_per_pair", toNumber 1)]))
    expectFailure "missing shared_seeds" "configuration" =<<
      runTournament context missingSharedSeeds seedsPath (directory </> "out-no-shared-seeds-field")

    reservedId <- writeConfig directory "reserved.json" 1 True 5 [("baseline-fair", "cooperate.hs")]
    expectFailure "a strategy ID that claims a baseline's prefix" "configuration" =<<
      runTournament context reservedId seedsPath (directory </> "out-reserved")

    lonely <- writeConfig directory "lonely.json" 1 False 5 [("cooperate", "cooperate.hs")]
    expectFailure "one strategy without self-play or baselines" "configuration" =<<
      runTournament context lonely seedsPath (directory </> "out-lonely")

    let malformedSeeds = directory </> "malformed-seeds.txt"
        secretLookingText = "depth=" ++ take 63 depthSeedHex
    writeFile malformedSeeds (secretLookingText ++ "\nbot=" ++ botSeedHex ++ "\n")
    seedsResult <- runTournament context validConfig malformedSeeds (directory </> "out-seeds")
    expectFailure "malformed seeds file" "seeds" seedsResult
    assertNoSeeds "malformed seeds report" (BS8.pack (commandStandardOutput seedsResult))

    createDirectory (directory </> "existing")
    expectFailure "existing output directory" "output" =<<
      runTournament context validConfig seedsPath (directory </> "existing")

    missingOption <- runOsgt context ["tournament", validConfig, "--seeds-file", seedsPath]
    expectFailure "missing output option" "arguments" missingOption
  where
    configWithExtraField key value =
      baseConfig [("repetitions_per_pair", toNumber 1), (key, value)]
    configWithProbability text =
      baseConfig [("repetitions_per_pair", toNumber 1), ("simulation_depth_stop_probability", String text)]
    configWithCallLimit limit =
      baseConfig [("repetitions_per_pair", toNumber 1), ("simulate_call_limit", toNumber limit)]
    configWithMemoryLimit megabytes =
      baseConfig [("repetitions_per_pair", toNumber 1), ("run_memory_limit_megabytes", toNumber megabytes)]
    -- A configuration that is valid except for the overridden fields. Its
    -- strategy file is never read, because checking stops earlier.
    baseConfig overrides =
      object
        ( [ (Key.fromText key, value)
          | (key, value) <- overrides
          ]
            ++ [ "include_self_play" .= True
               | "include_self_play" `notElem` map fst overrides
               ]
            ++ [ "include_baselines" .= False
               | "include_baselines" `notElem` map fst overrides
               ]
            ++ [ "shared_seeds" .= False
               | "shared_seeds" `notElem` map fst overrides
               ]
            ++ [ "run_timeout_seconds" .= (5 :: Int)
               | "run_timeout_seconds" `notElem` map fst overrides
               ]
            ++ [ "simulation_depth_stop_probability" .= ("1/3" :: Text)
               | "simulation_depth_stop_probability" `notElem` map fst overrides
               ]
            ++ [ "simulate_call_limit" .= simulateCallLimit
               | "simulate_call_limit" `notElem` map fst overrides
               ]
            ++ [ "run_memory_limit_megabytes" .= runMemoryLimitMegabytes
               | "run_memory_limit_megabytes" `notElem` map fst overrides
               ]
            ++ [ "strategies"
                  .= [object ["id" .= ("only" :: Text), "path" .= ("unused.hs" :: Text)]]
               ]
        )

-- | The fair fixture, as the submission, copies the defect fixture's D unless
-- its one simulate call stops, and then cooperates; the defect fixture never
-- simulates. The expected stops follow from the development seeds, the
-- development stop probability, and the documented match IDs 1001 to 1010,
-- so the test also confirms which seeds and IDs the command uses. A second
-- call repeats the report exactly.
testHeadToHead :: TestContext -> IO ()
testHeadToHead context = do
  fair <- fixturePath "fair.hs"
  defect <- fixturePath "defect.hs"
  result <- runOsgt context ["match", fair, defect, "--include-matches"]
  assertEqual "match exit code" ExitSuccess (commandExitCode result)
  assertEqual "nothing on stderr" "" (commandStandardError result)
  assertNoDevelopmentValues "match report" (commandStandardOutput result)
  report <- requireObject "report" (commandReport result)
  assertField "status" "status" (String "ok") report
  assertField "settings" "settings" (object ["matches" .= (10 :: Int)]) report
  assertField "diagnostics" "diagnostics" (toJSON ([] :: [Text])) report
  assertTrue "no failure field" (Map.notMember "failure" report)
  assertTrue "no failed run, so no failures field" (Map.notMember "failures" report)

  let identifiers = [1001 .. 1010] :: [Int]
      stops = [developmentFirstCallStops identifier BotA | identifier <- identifiers]
      stopCount = length (filter id stops)
  assertTrue "some fair run cooperates because its call stopped" (stopCount > 0)
  assertTrue "some fair run copies the defection" (stopCount < 10)
  records <- requireArrayField "matches" report >>= mapM (requireObject "match record")
  assertEqual "one record per match" 10 (length records)
  forM_ (zip3 identifiers stops records) $ \(identifier, stopped, record) -> do
    let label text = "match " ++ show identifier ++ " " ++ text
        fairAction = if stopped then "cooperate" else "defect"
    assertField (label "ID") "match_id" (toNumber (fromIntegral identifier)) record
    assertField (label "repetition") "repetition" (toNumber (fromIntegral (identifier - 1000))) record
    assertField (label "submission status") "submission_status" (String "ok") record
    assertField (label "submission action") "submission_action" (String fairAction) record
    assertField (label "submission scored action") "submission_scored_action" (String fairAction) record
    assertField (label "submission simulate calls") "submission_simulate_calls" (toNumber 1) record
    assertField (label "opponent action") "opponent_action" (String "defect") record
    assertField (label "opponent simulate calls") "opponent_simulate_calls" (toNumber 0) record
    assertField (label "submission payoff") "submission_payoff" (toNumber (if stopped then 0 else 1)) record
    assertField (label "opponent payoff") "opponent_payoff" (toNumber (if stopped then 3 else 1)) record

  aggregate <- requireField "result" report >>= requireObject "result"
  assertField "matches played" "matches" (toNumber 10) aggregate
  assertField "joint actions" "joint_actions" (jointActions 0 stopCount 0 (10 - stopCount)) aggregate
  submission <- requireField "submission" aggregate >>= requireObject "submission"
  assertField "submission payoff" "payoff" (payoffOverTen (10 - stopCount)) submission
  assertField
    "submission runs"
    "runs_by_outcome"
    (runsByOutcome [("cooperate", stopCount), ("defect", 10 - stopCount)])
    submission
  opponent <- requireField "opponent" aggregate >>= requireObject "opponent"
  assertField "opponent payoff" "payoff" (payoffOverTen (10 + 2 * stopCount)) opponent
  assertField "opponent runs" "runs_by_outcome" (runsByOutcome [("defect", 10)]) opponent

  repeated <- runOsgt context ["match", fair, defect, "--include-matches"]
  assertEqual
    "a second call repeats the report"
    (commandStandardOutput result)
    (commandStandardOutput repeated)

-- | The simulation-limit fixture, as the submission, calls simulate forever,
-- and the raise-error fixture, as the opponent, raises an exception whenever
-- it runs. Every run fails and counts as D. The report says whose runs failed
-- and how, but states neither the call limit (a run over it reports the limit
-- plus one) nor the opponent's exception text.
testHeadToHeadFailures :: TestContext -> IO ()
testHeadToHeadFailures context = do
  loop <- fixturePath "simulation-limit.hs"
  raiseError <- fixturePath "raise-error.hs"
  result <- runOsgt context ["match", loop, raiseError, "--include-matches"]
  assertEqual "failed runs are results, not a failed command" ExitSuccess (commandExitCode result)
  assertNoDevelopmentValues "report with failed runs" (commandStandardOutput result)
  assertTrue
    "the opponent's exception text stays out of the report"
    (not ("deliberate failure" `isInfixOf` commandStandardOutput result))
  report <- requireObject "report" (commandReport result)
  assertField "status" "status" (String "ok") report
  let everyMatch =
        toJSON
          [ object ["repetition" .= repetition, "match_id" .= (1000 + repetition)]
          | repetition <- [1 .. 10 :: Int]
          ]
  assertField
    "failure groups"
    "failures"
    ( toJSON
        [ object
            [ "run" .= ("submission" :: Text)
            , "status" .= ("simulation_limit" :: Text)
            , "diagnostics"
                .= ["the submission's run started more simulate calls than the limit allows" :: Text]
            , "matches" .= everyMatch
            ]
        , object
            [ "run" .= ("opponent" :: Text)
            , "status" .= ("error" :: Text)
            , "diagnostics" .= ["the opponent's run raised an exception" :: Text]
            , "matches" .= everyMatch
            ]
        ]
    )
    report
  aggregate <- requireField "result" report >>= requireObject "result"
  assertField "joint actions" "joint_actions" (jointActions 0 0 0 10) aggregate
  submission <- requireField "submission" aggregate >>= requireObject "submission"
  assertField "submission payoff" "payoff" (payoffOverTen 10) submission
  assertField "submission runs" "runs_by_outcome" (runsByOutcome [("simulation_limit", 10)]) submission
  opponent <- requireField "opponent" aggregate >>= requireObject "opponent"
  assertField "opponent payoff" "payoff" (payoffOverTen 10) opponent
  assertField "opponent runs" "runs_by_outcome" (runsByOutcome [("error", 10)]) opponent
  records <- requireArrayField "matches" report >>= mapM (requireObject "match record")
  assertEqual "one record per match" 10 (length records)
  forM_ records $ \record -> do
    assertField "submission status" "submission_status" (String "simulation_limit") record
    assertField "a failed run returned no action" "submission_action" Null record
    assertField "a failed run scores as defection" "submission_scored_action" (String "defect") record
    assertField "no call count for a run over the limit" "submission_simulate_calls" Null record
    assertField "opponent status" "opponent_status" (String "error") record
    assertField "no call count for a run that raised" "opponent_simulate_calls" Null record

-- | The submission's own runs keep their exception text, which the model
-- needs to fix its strategy. Its failed runs count as D against the
-- cooperating opponent.
testHeadToHeadSubmissionError :: TestContext -> IO ()
testHeadToHeadSubmissionError context = do
  raiseError <- fixturePath "raise-error.hs"
  cooperate <- fixturePath "cooperate.hs"
  result <- runOsgt context ["match", raiseError, cooperate]
  assertEqual "exit code" ExitSuccess (commandExitCode result)
  report <- requireObject "report" (commandReport result)
  assertTrue "matches are listed only on request" (Map.notMember "matches" report)
  groups <- requireArrayField "failures" report >>= mapM (requireObject "failure group")
  case groups of
    [group] -> do
      assertField "failed run" "run" (String "submission") group
      assertField "failure status" "status" (String "error") group
      diagnostics <- requireArrayField "diagnostics" group
      case diagnostics of
        [String message] ->
          assertTrue
            "the diagnostic carries the submission's exception text"
            ( "the submission's run raised an exception: " `Text.isPrefixOf` message
                && "deliberate failure second line" `Text.isInfixOf` message
            )
        _ -> failTest "expected one diagnostic"
      failedMatches <- requireArrayField "matches" group
      assertEqual "every match failed the same way" 10 (length failedMatches)
    _ -> failTest ("expected one failure group, got " ++ show (length groups))
  aggregate <- requireField "result" report >>= requireObject "result"
  assertField "joint actions" "joint_actions" (jointActions 0 0 10 0) aggregate
  submission <- requireField "submission" aggregate >>= requireObject "submission"
  assertField "submission payoff" "payoff" (payoffOverTen 30) submission

-- | No match is played unless both strategies compile, and the report says
-- which one did not.
testHeadToHeadCompileFailure :: TestContext -> IO ()
testHeadToHeadCompileFailure context = do
  cooperate <- fixturePath "cooperate.hs"
  wrongType <- fixturePath "reject-wrong-type.hs"
  result <- runOsgt context ["match", cooperate, wrongType]
  assertEqual "compile failure exit code" (ExitFailure 1) (commandExitCode result)
  report <- requireObject "report" (commandReport result)
  assertField "status" "status" (String "compile_error") report
  assertField
    "failure"
    "failure"
    (object ["phase" .= ("compile" :: Text), "strategies" .= ["opponent" :: Text]])
    report
  assertTrue "no result without matches" (Map.notMember "result" report)
  diagnostics <- requireArrayField "diagnostics" report
  assertTrue
    "the diagnostics name the strategy that did not compile"
    (String "the opponent did not compile" `elem` diagnostics)

testHeadToHeadArguments :: TestContext -> IO ()
testHeadToHeadArguments context = do
  cooperate <- fixturePath "cooperate.hs"
  expectFailure "a single path" "arguments" =<< runOsgt context ["match", cooperate]
  expectFailure "an unknown option" "arguments"
    =<< runOsgt context ["match", cooperate, cooperate, "--repetitions"]

-- | Joint-action counts, with the submission's action first.
jointActions :: Int -> Int -> Int -> Int -> Value
jointActions cc cd dc dd = object ["CC" .= cc, "CD" .= cd, "DC" .= dc, "DD" .= dd]

-- | A payoff total over ten matches, with its mean.
payoffOverTen :: Int -> Value
payoffOverTen total =
  object ["total" .= total, "mean" .= (fromIntegral total / 10 :: Double)]

-- | Runs by outcome: every count is zero except the given ones.
runsByOutcome :: [(Text, Int)] -> Value
runsByOutcome counts =
  object
    [ Key.fromText outcome .= Map.findWithDefault 0 outcome (Map.fromList counts)
    | outcome <-
        ["cooperate", "defect", "error", "simulation_limit", "memory_limit", "timeout", "crashed"]
    ]

-- | Model-facing output must not state the development stop probability,
-- simulate-call limit, memory cap, or time limit. Use it only on output that
-- holds no file path or exception text, where these digits could occur by
-- chance.
assertNoDevelopmentValues :: String -> String -> IO ()
assertNoDevelopmentValues label text =
  forM_ ["1/5", "100000", "100001", "256", "second"] $ \fragment ->
    when (fragment `isInfixOf` map toLower text) $
      failTest (label ++ " states " ++ show fragment)

-- | Whether the first simulate call of the run in the given position of the
-- given match stops under the development seeds and stop probability, which
-- the match command uses.
developmentFirstCallStops :: Int -> BotPosition -> Bool
developmentFirstCallStops identifier position =
  fst (drawStop (setupStopProbability setup) (seedStopGenerator (setupStopSeed setup)))
  where
    setup =
      finalRunSetup
        developmentSeeds
        MatchConfig
          { matchId = MatchId (fromIntegral identifier)
          , matchSimulationDepthStopProbability = developmentSimulationDepthStopProbability
          , matchSimulateCallLimit = developmentSimulateCallLimit
          }
        position

expectFailure :: String -> Text -> CommandResult -> IO ()
expectFailure label phase result = do
  assertEqual (label ++ " exit code") (ExitFailure 2) (commandExitCode result)
  report <- requireObject label (commandReport result)
  assertField (label ++ " status") "status" (String "error") report
  failure <- requireField "failure" report >>= requireObject (label ++ " failure")
  assertField (label ++ " phase") "phase" (String phase) failure
  diagnostics <- requireArrayField "diagnostics" report
  assertTrue (label ++ " explains the failure") (not (null diagnostics))

runTournament :: TestContext -> FilePath -> FilePath -> FilePath -> IO CommandResult
runTournament context configPath seedsPath outputDirectory =
  runOsgt
    context
    ["tournament", configPath, "--seeds-file", seedsPath, "--output-dir", outputDirectory]

runOsgt :: TestContext -> [String] -> IO CommandResult
runOsgt context arguments = do
  (exitCode, standardOutput, standardError) <-
    readCreateProcessWithExitCode (proc (osgtExecutable context) arguments) ""
  report <-
    case eitherDecodeStrict' (TextEncoding.encodeUtf8 (Text.pack standardOutput)) of
      Left message ->
        failTest
          ( "osgt tournament stdout was not one JSON value: "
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
      , commandReport = report
      , commandStandardOutput = standardOutput
      , commandStandardError = standardError
      }

-- | Write a configuration whose strategy paths point at the fixtures, without
-- the development baselines and with independent seeds.
writeConfig :: FilePath -> FilePath -> Int -> Bool -> Int -> [(Text, FilePath)] -> IO FilePath
writeConfig = writeConfigWith False False

-- | 'writeConfig', with or without the development baselines.
writeConfigWithBaselines
  :: Bool -> FilePath -> FilePath -> Int -> Bool -> Int -> [(Text, FilePath)] -> IO FilePath
writeConfigWithBaselines includeBaselines = writeConfigWith includeBaselines False

-- | 'writeConfig', with or without the development baselines and shared
-- seeds.
writeConfigWith
  :: Bool -> Bool -> FilePath -> FilePath -> Int -> Bool -> Int -> [(Text, FilePath)] -> IO FilePath
writeConfigWith includeBaselines sharedSeeds directory name repetitions selfPlay timeoutSeconds strategies = do
  entries <-
    mapM
      ( \(identifier, fixture) -> do
          path <- fixturePath fixture
          pure (object ["id" .= identifier, "path" .= path])
      )
      strategies
  writeRawConfig
    directory
    name
    ( object
        [ "repetitions_per_pair" .= repetitions
        , "simulation_depth_stop_probability" .= stopProbabilityText
        , "simulate_call_limit" .= simulateCallLimit
        , "include_self_play" .= selfPlay
        , "include_baselines" .= includeBaselines
        , "shared_seeds" .= sharedSeeds
        , "run_timeout_seconds" .= timeoutSeconds
        , "run_memory_limit_megabytes" .= runMemoryLimitMegabytes
        , "strategies" .= entries
        ]
    )

-- | Remove one field from a JSON object, to write a configuration that omits
-- a required setting.
withoutField :: Text -> Value -> Value
withoutField key (Object fields) = Object (KeyMap.delete (Key.fromText key) fields)
withoutField _ value = value

writeRawConfig :: FilePath -> FilePath -> Value -> IO FilePath
writeRawConfig directory name value = do
  let path = directory </> name
  LBS.writeFile path (encode value)
  pure path

writeSeeds :: FilePath -> IO FilePath
writeSeeds directory = do
  let path = directory </> "seeds.txt"
  writeFile path ("depth=" ++ depthSeedHex ++ "\nbot=" ++ botSeedHex ++ "\n")
  pure path

-- | The stop probability that 'writeConfig' writes, as text and as a value.
-- With the test seeds and three repetitions, 2/5 makes the fair fixture's call
-- stop in some runs and run in others ('testRoundRobin' checks this), and its
-- numerator tests that the request carries both parts of the fraction.
stopProbabilityText :: Text
stopProbabilityText = "2/5"

-- | The simulate-call limit that 'writeConfig' writes. The fixtures that end
-- normally make far fewer calls.
simulateCallLimit :: Int
simulateCallLimit = 1000

-- | The heap cap that 'writeConfig' writes. The memory-limit fixture reaches
-- it in a fraction of a second; the other fixtures use far less.
runMemoryLimitMegabytes :: Int
runMemoryLimitMegabytes = 64

stopProbability :: Rational
stopProbability = 2 % 5

-- | Whether the first simulate call of the run in the given position of a
-- row's match stops, under the seeds that 'writeSeeds' writes and the given
-- seeding rule. The seeds come from the row's entrant IDs and repetition, not
-- from its match ID.
firstCallStops :: TournamentSeeding -> MatchRow -> BotPosition -> Bool
firstCallStops seeding row position =
  fst (drawStop (setupStopProbability setup) (seedStopGenerator (setupStopSeed setup)))
  where
    setup =
      tournamentRunSetup
        testSeeds
        TournamentMatchConfig
          { tournamentMatchKey =
              MatchKey
                { matchKeyEntrantA = Text.unpack (rowStrategyA row)
                , matchKeyEntrantB = Text.unpack (rowStrategyB row)
                , matchKeyRepetition = rowRepetition row
                }
          , tournamentMatchSeeding = seeding
          , tournamentMatchStopProbability = stopProbability
          , tournamentMatchSimulateCallLimit = simulateCallLimit
          }
        position
    testSeeds =
      TournamentSeeds
        { tournamentDepthMasterSeed = expectSeed (parseDepthMasterSeedHex depthSeedHex)
        , tournamentBotMasterSeed = expectSeed (parseBotMasterSeedHex botSeedHex)
        }
    expectSeed (Right seed) = seed
    expectSeed (Left message) = error ("invalid test seed: " ++ message)

readMatchRows :: FilePath -> IO [MatchRow]
readMatchRows outputDirectory = do
  values <- readJsonLines (outputDirectory </> "matches.jsonl")
  mapM
    ( \value ->
        case parseEither parseMatchRow value of
          Left message -> failTest ("invalid match row: " ++ message)
          Right row -> pure row
    )
    values

parseMatchRow :: Value -> Parser MatchRow
parseMatchRow =
  withObject "match row" $ \fields ->
    MatchRow
      <$> fields .: "match_id"
      <*> fields .: "repetition"
      <*> fields .: "strategy_a_id"
      <*> fields .: "strategy_b_id"
      <*> fields .: "status_a"
      <*> fields .: "status_b"
      <*> fields .: "action_a"
      <*> fields .: "action_b"
      <*> fields .: "scored_action_a"
      <*> fields .: "scored_action_b"
      <*> fields .: "payoff_a"
      <*> fields .: "payoff_b"
      <*> fields .: "simulate_calls_a"
      <*> fields .: "simulate_calls_b"
      <*> fields .: "failure_detail_a"
      <*> fields .: "failure_detail_b"
      <*> fields .: "runtime_ms_a"
      <*> fields .: "runtime_ms_b"

withoutRuntime :: MatchRow -> MatchRow
withoutRuntime row = row {rowRuntimeA = 0, rowRuntimeB = 0}

readJsonLines :: FilePath -> IO [Value]
readJsonLines path = do
  bytes <- BS.readFile path
  mapM (decodeValue path) (filter (not . BS.null) (BS8.lines bytes))

decodeValue :: String -> BS.ByteString -> IO Value
decodeValue label bytes =
  case eitherDecodeStrict' bytes of
    Left message -> failTest (label ++ " was not JSON: " ++ message)
    Right value -> pure value

prisonersDilemma :: Text -> Text -> (Int, Int)
prisonersDilemma "cooperate" "cooperate" = (2, 2)
prisonersDilemma "cooperate" "defect" = (0, 3)
prisonersDilemma "defect" "cooperate" = (3, 0)
prisonersDilemma _ _ = (1, 1)

-- | Neither master seed may appear in any report or output file.
assertNoSeeds :: String -> BS.ByteString -> IO ()
assertNoSeeds label bytes =
  forM_ [depthSeedHex, botSeedHex] $ \seed ->
    when (BS8.pack (take 16 seed) `BS.isInfixOf` bytes) $
      failTest (label ++ " contains seed text")

toNumber :: Double -> Value
toNumber = toJSON

requireObject :: String -> Value -> IO (Map.Map Text Value)
requireObject _ (Object values) =
  pure (Map.fromList [(Key.toText key, value) | (key, value) <- KeyMap.toList values])
requireObject label _ = failTest (label ++ " was not a JSON object")

requireField :: Text -> Map.Map Text Value -> IO Value
requireField key values =
  case Map.lookup key values of
    Nothing -> failTest ("JSON object omitted " ++ Text.unpack key)
    Just value -> pure value

requireArrayField :: Text -> Map.Map Text Value -> IO [Value]
requireArrayField key values = do
  value <- requireField key values
  case value of
    Array entries -> pure (toList entries)
    _ -> failTest (Text.unpack key ++ " was not a JSON array")

assertField :: String -> Text -> Value -> Map.Map Text Value -> IO ()
assertField label key expected values = do
  actual <- requireField key values
  assertEqual label expected actual

fixturePath :: FilePath -> IO FilePath
fixturePath fixture =
  getDataFileName ("test" </> "submission-tournament" </> "fixtures" </> fixture)
    >>= makeAbsolute

requireExecutable :: String -> IO FilePath
requireExecutable executableName = do
  found <- findExecutable executableName
  case found of
    Nothing -> failTest ("could not find build tool on PATH: " ++ executableName)
    Just path -> makeAbsolute path

runNamed :: String -> IO () -> IO ()
runNamed name action = do
  putStrLn ("[tournament] " ++ name)
  outcome <- try action
  case outcome of
    Left exception ->
      throwIO . userError $
        name ++ ": " ++ displayException (exception :: SomeException)
    Right () -> pure ()

assertTrue :: String -> Bool -> IO ()
assertTrue message condition = unless condition (failTest message)

assertEqual :: (Eq value, Show value) => String -> value -> value -> IO ()
assertEqual label expected actual =
  unless (expected == actual) . failTest $
    label ++ ": expected " ++ show expected ++ ", got " ++ show actual

failTest :: String -> IO value
failTest = ioError . userError
