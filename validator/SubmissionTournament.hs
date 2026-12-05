{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}

-- | The @osgt tournament@ command. It compiles every configured strategy under
-- the same restrictions as @validate@, links all of them into one runner
-- (followed by the development baselines when the configuration includes
-- them), and plays the fixed round-robin match list one match at a time. Each
-- final bot run happens in its own child process with its own time limit, so
-- a crash or timeout belongs to one run, and the other run of the match still
-- produces its action. A match's seeds come from its entrants' IDs and its
-- repetition, or with shared seeds from its repetition alone, never from its
-- place in the list. The @match@ command ("SubmissionMatch") plays its two
-- strategies with the same compilation, runner, and match functions, but
-- numbers its matches for their seeds, as the development suite does.
module SubmissionTournament
  ( TournamentReport
  , encodeTournamentReport
  , tournamentErrorReport
  , tournamentExitCode
  , runTournament
    -- * Shared with the match command
  , InfrastructureFailure
  , MatchRecord (..)
  , RunSetups
  , StrategyCompilation (..)
  , TournamentStatus (..)
  , buildTournamentRunner
  , compilationFailureStatus
  , compileStrategy
  , numberedRunSetups
  , playMatch
  , runStatusText
  ) where

import Control.Exception (IOException, SomeException, displayException, try)
import Control.Monad (filterM, forM_, unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (ToJSON (toJSON), Value (Null), encode, object, (.=))
import qualified Data.Aeson.Key as Key
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.ByteString.Lazy (ByteString)
import qualified Data.ByteString.Lazy as LBS
import qualified Data.ByteString.Lazy.Char8 as LBS8
import Data.Char (isControl, isHexDigit)
import Data.List (stripPrefix)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.Encoding.Error as TEE
import Data.Version (showVersion)
import GHC.Clock (getMonotonicTimeNSec)
import Game (Action (C, D))
import Match
  ( BotPosition (BotA, BotB)
  , FinalRunSetup
  , MatchConfig (..)
  , MatchId (..)
  , MatchKey (..)
  , TournamentMatchConfig (..)
  , TournamentSeeding (IndependentSeeds, SharedSeeds)
  , TournamentSeeds
  , finalRunSetup
  , tournamentRunSetup
  )
import SubmissionValidation
  ( CapturedOutput (..)
  , CompilerMode (ObjectCodeForUnit)
  , ProcessResult (..)
  , Toolchain (..)
  , ValidationResult (..)
  , ValidationStatus (..)
  , checkSubmissionSource
  , checkerCompilerVersion
  , classifyCompilation
  , compilerDiagnostics
  , discoverBuildToolchain
  , findProjectRoot
  , heapExhaustedExitCode
  , runCapturedProcess
  , runCapturedProcessWithInput
  , runCompiler
  , runnerCompilerArguments
  , runnerMemoryLimitArguments
  , sanitizedEnvironment
  , submissionWrapperSource
  )
import System.Directory
  ( createDirectory
  , doesFileExist
  , doesPathExist
  , findExecutable
  , removeFile
  )
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (IOMode (WriteMode), hFlush, hPutStrLn, stderr, withFile)
import System.IO.Temp (withSystemTempDirectory)
import Text.Read (readMaybe)
import Tournament
  ( CompletedMatch (..)
  , PlannedMatch (..)
  , RunFailure (..)
  , RunOutcome (..)
  , StrategySummary (..)
  , identicalPlayGroups
  , planTournament
  , scoredAction
  , scoredPayoffs
  , summarizeStrategies
  )
import TournamentConfig
  ( StrategyEntry (..)
  , TournamentConfig (..)
  , baselineEntrantIds
  , configBaselineCount
  , configEntrantIds
  , rationalText
  , readTournamentConfig
  , readTournamentSeeds
  )
import TournamentChild (renderRunRequest)
import TournamentSeeds (randomnessFormatVersion)

data TournamentStatus
  = TournamentOk
  | TournamentCompileError
  | TournamentError
  deriving (Eq, Show)

-- | Everything the command reports. A phase that never ran leaves its fields
-- empty.
data TournamentReport = TournamentReport
  { reportStatus :: !TournamentStatus
  , reportConfig :: !(Maybe TournamentConfig)
  , reportCompilations :: [StrategyCompilation]
  , -- | 'Nothing' when no match started.
    reportMatches :: !(Maybe [MatchRecord])
  , reportDiagnostics :: [String]
  , reportFailure :: !(Maybe FailureContext)
  , -- | The code that ran the tournament, when git could say.
    reportCodeVersion :: !(Maybe CodeVersion)
  }

data FailureContext = FailureContext
  { failurePhase :: String
  , failureMatchId :: Maybe MatchId
  }

-- | The git commit of the repository whose build ran the tournament, and
-- whether its tracked files differed from that commit. Until the randomness
-- rules are settled they change without a new 'randomnessFormatVersion', so
-- the commit is what identifies the rules a summary was produced under.
data CodeVersion = CodeVersion
  { versionCommit :: String
  , versionUncommittedChanges :: Bool
  }

data StrategyCompilation = StrategyCompilation
  { compilationEntry :: StrategyEntry
  , -- | SHA-256 of the source bytes, when the file could be read.
    compilationSourceHash :: Maybe String
  , compilationResult :: ValidationResult
  }

-- | A completed match together with each run's simulate calls, as its child
-- process reported them (unknown when the run errored, timed out, or
-- crashed), and how long each run's child process took.
data MatchRecord = MatchRecord
  { recordMatch :: !CompletedMatch
  , recordSimulateCallsA :: !(Maybe Int)
  , recordSimulateCallsB :: !(Maybe Int)
  , recordRuntimeMillisecondsA :: !Integer
  , recordRuntimeMillisecondsB :: !Integer
  }

-- | A failure of the tournament itself, as opposed to a failed bot run.
type InfrastructureFailure = [String]

-- | Compilation, registration, and linking share the limit used by the
-- @baselines@ command.
buildTimeoutSeconds :: Int
buildTimeoutSeconds = 30

-- | Run the command. When the output directory was created, the report is
-- also written there as @summary.json@; the caller prints it either way.
runTournament :: FilePath -> FilePath -> FilePath -> IO TournamentReport
runTournament configPath seedsPath outputDirectory = do
  codeVersion <- readCodeVersion
  let withCodeVersion report = report {reportCodeVersion = codeVersion}
  configResult <- readTournamentConfig configPath
  case configResult of
    Left message -> pure (withCodeVersion (tournamentErrorReport "configuration" [message]))
    Right config -> do
      seedsResult <- readTournamentSeeds seedsPath
      case seedsResult of
        Left message -> pure (withCodeVersion (configuredErrorReport config "seeds" [message]))
        Right seeds -> do
          outputResult <- createOutputDirectory outputDirectory
          case outputResult of
            Left message -> pure (withCodeVersion (configuredErrorReport config "output" [message]))
            Right () -> do
              outcome <- try (runConfiguredTournament config seeds outputDirectory)
              let report =
                    withCodeVersion $
                      case outcome of
                        Right completedReport -> completedReport
                        Left exception ->
                          configuredErrorReport
                            config
                            "infrastructure"
                            [ "tournament failed: "
                                ++ displayException (exception :: SomeException)
                            ]
              LBS.writeFile (outputDirectory </> "summary.json") (encodeTournamentReport report)
              pure report

-- | Ask git for the commit of the repository that this build of osgt belongs
-- to ('findProjectRoot') and whether its tracked files have changes. Untracked
-- files, such as tournament outputs, do not count. Any failure, including a
-- missing git or a copy without its repository, gives 'Nothing': the summary
-- then says the version is unknown, and the tournament runs as usual.
readCodeVersion :: IO (Maybe CodeVersion)
readCodeVersion = do
  outcome <- try askGit
  pure (either ignoreFailure id outcome)
  where
    ignoreFailure :: SomeException -> Maybe CodeVersion
    ignoreFailure _ = Nothing
    askGit = do
      root <- findProjectRoot
      found <- findExecutable "git"
      case found of
        Nothing -> pure Nothing
        Just git -> do
          environment <- sanitizedEnvironment
          let runGit arguments =
                runCapturedProcess buildTimeoutSeconds root environment git (["-C", root] ++ arguments)
          commitResult <- runGit ["rev-parse", "--verify", "HEAD"]
          statusResult <- runGit ["status", "--porcelain", "--untracked-files=no"]
          pure $
            case (commitResult, statusResult) of
              (ProcessCompleted ExitSuccess commitOutput _, ProcessCompleted ExitSuccess statusOutput _)
                | [commit] <- lines (decodeLenient (capturedBytes commitOutput))
                , length commit == 40
                , all isHexDigit commit ->
                    Just
                      CodeVersion
                        { versionCommit = commit
                        , versionUncommittedChanges = not (BS.null (capturedBytes statusOutput))
                        }
              _ -> Nothing

-- | Create a new, empty output directory. An existing path is refused, so a
-- run never mixes its files with those of an earlier run.
createOutputDirectory :: FilePath -> IO (Either String ())
createOutputDirectory path = do
  exists <- doesPathExist path
  if exists
    then pure (Left ("the output path already exists: " ++ path))
    else do
      created <- try (createDirectory path)
      pure $
        case created of
          Left exception ->
            Left ("could not create the output directory: " ++ show (exception :: IOException))
          Right () -> Right ()

runConfiguredTournament
  :: TournamentConfig
  -> TournamentSeeds
  -> FilePath
  -> IO TournamentReport
runConfiguredTournament config seeds outputDirectory = do
  let strategies = configStrategies config
      strategyCount = length strategies
      plannedMatches = configuredMatchList config
  writeMatchList outputDirectory (configEntrantIds config) plannedMatches
  toolchain <- discoverBuildToolchain
  withSystemTempDirectory "osgt-tournament-" $ \buildDirectory -> do
    compilations <-
      mapM
        ( \(index, entry) -> do
            hPutStrLn stderr $
              "Compiling strategy "
                ++ show (index + 1)
                ++ " of "
                ++ show strategyCount
                ++ ": "
                ++ strategyId entry
            compileStrategy toolchain buildDirectory index entry
        )
        (zip [0 ..] strategies)
    let compiledReport = (configuredReport config) {reportCompilations = compilations}
    case compilationFailureStatus compilations of
      Just status ->
        pure
          compiledReport
            { reportStatus = status
            , reportDiagnostics =
                ["one or more strategies did not compile; no match was played"]
            , reportFailure = Just (FailureContext "compile" Nothing)
            }
      Nothing -> do
        runnerResult <-
          buildTournamentRunner
            toolchain
            buildDirectory
            strategyCount
            (configIncludeBaselines config)
            (configRunMemoryLimitMegabytes config)
        case runnerResult of
          Left diagnostics ->
            pure
              compiledReport
                { reportStatus = TournamentError
                , reportDiagnostics = diagnostics
                , reportFailure = Just (FailureContext "runner_build" Nothing)
                }
          Right executable -> do
            (records, failure) <-
              playMatches config seeds outputDirectory executable plannedMatches
            pure $
              case failure of
                Nothing ->
                  compiledReport
                    { reportStatus = TournamentOk
                    , reportMatches = Just records
                    , reportFailure = Nothing
                    }
                Just (identifier, diagnostics) ->
                  compiledReport
                    { reportStatus = TournamentError
                    , reportMatches = Just records
                    , reportDiagnostics = diagnostics
                    , reportFailure = Just (FailureContext "match" (Just identifier))
                    }

-- | The fixed match list of a configuration: every pair of entrants, with the
-- matches among the configured strategies first ('planTournament').
configuredMatchList :: TournamentConfig -> [PlannedMatch]
configuredMatchList config =
  planTournament
    (length (configStrategies config))
    (configBaselineCount config)
    (configRepetitionsPerPair config)
    (configIncludeSelfPlay config)

-- | Write the fixed match list before anything is compiled, so it is on
-- record even when a later phase fails.
writeMatchList :: FilePath -> [String] -> [PlannedMatch] -> IO ()
writeMatchList outputDirectory entrantIds plannedMatches =
  withFile (outputDirectory </> "match-list.jsonl") WriteMode $ \handle ->
    forM_ plannedMatches $ \planned ->
      LBS8.hPutStrLn handle (encode (plannedMatchValue entrantIds planned))

-- | Every strategy must compile before any match runs, because the match list
-- was fixed from the complete configuration. A broken environment outranks a
-- rejected source.
compilationFailureStatus :: [StrategyCompilation] -> Maybe TournamentStatus
compilationFailureStatus compilations
  | any (== ValidationError) statuses = Just TournamentError
  | all (== ValidationAccepted) statuses = Nothing
  | otherwise = Just TournamentCompileError
  where
    statuses = map (validationStatus . compilationResult) compilations

-- | Preflight and compile one strategy as its own package unit, under the same
-- restrictions as @validate@. On success only @Submission.hi@ and
-- @Submission.o@ remain: the source and the type-check wrapper are removed
-- before the runner is compiled with access to the private runner package.
-- The function prints nothing; the tournament announces each strategy itself,
-- and the match command stays silent, like @baselines@.
compileStrategy
  :: Toolchain
  -> FilePath
  -> Int
  -> StrategyEntry
  -> IO StrategyCompilation
compileStrategy toolchain buildDirectory index entry = do
  sourceResult <- checkSubmissionSource (strategySourcePath entry)
  case sourceResult of
    Left validation ->
      pure
        StrategyCompilation
          { compilationEntry = entry
          , compilationSourceHash = Nothing
          , compilationResult = validation
          }
    Right sourceBytes -> do
      let directory = buildDirectory </> strategyDirectoryName index
          mode = ObjectCodeForUnit (submissionUnitId index)
      createDirectory directory
      BS.writeFile (directory </> "Submission.hs") sourceBytes
      writeFile (directory </> "CheckSubmission.hs") submissionWrapperSource
      compilation <-
        runCompiler mode buildTimeoutSeconds directory toolchain "CheckSubmission.hs"
      validation <-
        classifyCompilation mode buildTimeoutSeconds directory toolchain compilation
      when (validationStatus validation == ValidationAccepted) $ do
        requireFile (directory </> "Submission.hi")
        requireFile (directory </> "Submission.o")
        mapM_
          (removeFile . (directory </>))
          [ "Submission.hs"
          , "CheckSubmission.hs"
          , "CheckSubmission.hi"
          , "CheckSubmission.o"
          ]
      pure
        StrategyCompilation
          { compilationEntry = entry
          , compilationSourceHash = Just (sourceDigest sourceBytes)
          , compilationResult = validation
          }

-- | Link every compiled strategy into one runner executable:
--
-- 1. register each strategy's unit in a scratch package database;
-- 2. generate a Main that imports each unit's @Submission@ module by package
--    name and passes the bots to 'TournamentChild.runTournamentChild',
--    followed by the development baselines when @includeBaselines@ is set;
-- 3. compile that Main with the private runner package exposed, then link it
--    with every strategy's object file.
--
-- GHC sees only the strategies' interface and object files at this point, so
-- it cannot recompile submitted source with the runner's package access. The
-- baselines come from the runner package itself. The link step caps the heap
-- of every run, baselines' included, at @memoryLimitMegabytes@.
buildTournamentRunner
  :: Toolchain
  -> FilePath
  -> Int
  -> Bool
  -> Int
  -> IO (Either InfrastructureFailure FilePath)
buildTournamentRunner toolchain buildDirectory strategyCount includeBaselines memoryLimitMegabytes = do
  packageToolResult <- findPackageTool toolchain
  case packageToolResult of
    Left diagnostics -> pure (Left diagnostics)
    Right packageTool -> do
      environment <- sanitizedEnvironment
      let databasePath = buildDirectory </> "submissions.db"
          runnerDirectory = buildDirectory </> "runner"
          executable = runnerDirectory </> "osgt-tournament-runner"
          indices = [0 .. strategyCount - 1]
          packageToolDatabases =
            [ "--global"
            , "--package-db=" ++ toolchainStorePackageDb toolchain
            , "--package-db=" ++ toolchainLocalPackageDb toolchain
            , "--package-db=" ++ databasePath
            ]
          runnerArguments =
            runnerCompilerArguments toolchain
              ++ ["-package-db", databasePath]
              ++ concat [["-package-id", submissionUnitId index] | index <- indices]
          registerStrategy index = do
            let registrationPath = buildDirectory </> (submissionUnitId index ++ ".conf")
            writeFile registrationPath (submissionRegistration toolchain index)
            runBuildStep
              "registering a compiled strategy"
              buildDirectory
              environment
              packageTool
              (packageToolDatabases ++ ["register", registrationPath])
      createDirectory runnerDirectory
      writeFile
        (runnerDirectory </> "Main.hs")
        (tournamentRunnerSource strategyCount includeBaselines)
      built <-
        runSteps
          ( [ runBuildStep
                "creating the strategy package database"
                buildDirectory
                environment
                packageTool
                ["init", databasePath]
            ]
              ++ map registerStrategy indices
              ++ [ runBuildStep
                    "compiling the tournament runner"
                    runnerDirectory
                    environment
                    (toolchainCompiler toolchain)
                    ( runnerArguments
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
                 , runBuildStep
                    "linking the tournament runner"
                    runnerDirectory
                    environment
                    (toolchainCompiler toolchain)
                    ( runnerArguments
                        ++ runnerMemoryLimitArguments memoryLimitMegabytes
                        ++ ["-v0", "Main.o"]
                        ++ [ buildDirectory </> strategyDirectoryName index </> "Submission.o"
                           | index <- indices
                           ]
                        ++ ["-o", executable]
                    )
                 , checkRunnerProtocol runnerDirectory environment executable
                 ]
          )
      pure (fmap (const executable) built)

-- | Run build steps in order, stopping at the first failure.
runSteps :: [IO (Either InfrastructureFailure ())] -> IO (Either InfrastructureFailure ())
runSteps [] = pure (Right ())
runSteps (step : rest) = do
  outcome <- step
  case outcome of
    Left diagnostics -> pure (Left diagnostics)
    Right () -> runSteps rest

runBuildStep
  :: String
  -> FilePath
  -> [(String, String)]
  -> FilePath
  -> [String]
  -> IO (Either InfrastructureFailure ())
runBuildStep label workingDirectory environment executable arguments = do
  result <-
    runCapturedProcess buildTimeoutSeconds workingDirectory environment executable arguments
  pure $
    case result of
      ProcessCompleted ExitSuccess _ _ -> Right ()
      ProcessCompleted (ExitFailure code) standardOutput standardError ->
        Left
          ( (label ++ " failed with exit code " ++ show code)
              : compilerDiagnostics standardOutput standardError
          )
      ProcessExceededTime standardOutput standardError ->
        Left
          ( (label ++ " exceeded the " ++ show buildTimeoutSeconds ++ "-second limit")
              : compilerDiagnostics standardOutput standardError
          )

-- | Send the new runner a request that it must refuse. A correct refusal
-- shows that the runner starts and speaks the protocol, so a later abnormal
-- exit can be attributed to the bot run rather than to a broken runner.
checkRunnerProtocol
  :: FilePath
  -> [(String, String)]
  -> FilePath
  -> IO (Either InfrastructureFailure ())
checkRunnerProtocol workingDirectory environment executable = do
  result <-
    runCapturedProcessWithInput
      (Just (BS8.pack "OSGT_RUN_REQUEST_V3 probe\n"))
      buildTimeoutSeconds
      workingDirectory
      environment
      executable
      []
  pure $
    case result of
      ProcessCompleted ExitSuccess standardOutput _
        | isBadRequest standardOutput -> Right ()
      ProcessCompleted _ standardOutput standardError ->
        Left
          ( "the tournament runner did not refuse a malformed request as expected"
              : compilerDiagnostics standardOutput standardError
          )
      ProcessExceededTime standardOutput standardError ->
        Left
          ( "the tournament runner did not answer a malformed request in time"
              : compilerDiagnostics standardOutput standardError
          )
  where
    isBadRequest output =
      "OSGT_RUN_V3 bad_request " `BS.isPrefixOf` capturedBytes output

-- | Find the ghc-pkg that belongs to the selected compiler, in the compiler's
-- own directory, and require it to report the same version.
findPackageTool :: Toolchain -> IO (Either InfrastructureFailure FilePath)
findPackageTool toolchain = do
  let compilerDirectory = takeDirectory (toolchainCompiler toolchain)
      version = showVersion checkerCompilerVersion
  candidates <-
    filterM
      doesFileExist
      [ compilerDirectory </> ("ghc-pkg-" ++ version)
      , compilerDirectory </> "ghc-pkg"
      ]
  case candidates of
    [] ->
      pure (Left ["could not find ghc-pkg next to " ++ toolchainCompiler toolchain])
    packageTool : _ -> do
      environment <- sanitizedEnvironment
      result <-
        runCapturedProcess
          buildTimeoutSeconds
          compilerDirectory
          environment
          packageTool
          ["--version"]
      pure $
        case result of
          ProcessCompleted ExitSuccess standardOutput _
            | lastWord (decodeLenient (capturedBytes standardOutput)) == Just version ->
                Right packageTool
          _ ->
            Left [packageTool ++ " does not report GHC package manager version " ++ version]
  where
    lastWord text =
      case words text of
        [] -> Nothing
        wordsFound -> Just (last wordsFound)

-- | Registration for one compiled strategy's unit. @${pkgroot}@ is the
-- directory that holds the package database, here the build directory, so
-- the registration contains no absolute path.
submissionRegistration :: Toolchain -> Int -> String
submissionRegistration toolchain index =
  unlines
    [ "name: " ++ unitId
    , "version: 0"
    , "id: " ++ unitId
    , "key: " ++ unitId
    , "exposed: True"
    , "exposed-modules: Submission"
    , "import-dirs: ${pkgroot}/" ++ strategyDirectoryName index
    , "depends: " ++ toolchainBaseUnitId toolchain ++ " " ++ toolchainApiUnitId toolchain
    ]
  where
    unitId = submissionUnitId index

-- | The generated runner's Main. It names strategies only by position, never
-- by configured ID or path. When included, the baselines follow the
-- strategies in the order of 'Baselines.baselines', the list that
-- 'TournamentConfig.baselineEntrantIds' also follows, so the runner's
-- positions agree with the match list.
tournamentRunnerSource :: Int -> Bool -> String
tournamentRunnerSource strategyCount includeBaselines =
  unlines $
    [ "{-# LANGUAGE PackageImports #-}"
    , "-- Generated by osgt tournament. Every strategy declares module Submission,"
    , "-- so each import names the strategy's own package unit."
    , "module Main (main) where"
    , ""
    ]
      ++ ["import Baselines (baselineBot, baselines)" | includeBaselines]
      ++ [ "import Strategy (Bot)"
         , "import TournamentChild (runTournamentChild)"
         ]
      ++ [ "import qualified \""
            ++ submissionUnitId index
            ++ "\" Submission as Submission"
            ++ show index
         | index <- indices
         ]
      ++ [ ""
         , "main :: IO ()"
         , "main = runTournamentChild (submissions ++ baselineBots)"
         , ""
         , "submissions :: [Bot]"
         , "submissions ="
         ]
      ++ map participantLine indices
      ++ [ "  ]"
         , ""
         , "baselineBots :: [Bot]"
         , if includeBaselines
            then "baselineBots = map baselineBot baselines"
            else "baselineBots = []"
         ]
  where
    indices = [0 .. strategyCount - 1]
    participantLine index =
      (if index == 0 then "  [ " else "  , ")
        ++ "Submission"
        ++ show index
        ++ ".submission"

-- | Package names may not end in a purely numeric component, hence the "s".
submissionUnitId :: Int -> String
submissionUnitId index = "osgt-submission-s" ++ show index

strategyDirectoryName :: Int -> FilePath
strategyDirectoryName index = "strategy-" ++ show index

requireFile :: FilePath -> IO ()
requireFile path = do
  exists <- doesFileExist path
  unless exists $
    ioError (userError ("GHC did not produce required artifact: " ++ path))

sourceDigest :: BS.ByteString -> String
sourceDigest bytes = show (hash bytes :: Digest SHA256)

-- | Play the planned matches in order, appending one JSON line per completed
-- match to @matches.jsonl@ as soon as it finishes. A failure of the tournament
-- itself stops play; failed bot runs do not.
playMatches
  :: TournamentConfig
  -> TournamentSeeds
  -> FilePath
  -> FilePath
  -> [PlannedMatch]
  -> IO ([MatchRecord], Maybe (MatchId, InfrastructureFailure))
playMatches config seeds outputDirectory executable plannedMatches =
  withFile (outputDirectory </> "matches.jsonl") WriteMode $ \logHandle -> do
    environment <- sanitizedEnvironment
    let play completed [] = pure (reverse completed, Nothing)
        play completed ((position, planned) : rest) = do
          hPutStrLn stderr $
            "Playing match " ++ show (position :: Int) ++ " of " ++ show matchCount
          outcome <-
            playMatch config (tournamentRunSetups config seeds) environment executable planned
          case outcome of
            Left diagnostics ->
              pure (reverse completed, Just (plannedMatchId planned, diagnostics))
            Right record -> do
              LBS8.hPutStrLn logHandle (encode (matchRecordValue entrantIds record))
              hFlush logHandle
              play (record : completed) rest
    play [] (zip [1 ..] plannedMatches)
  where
    entrantIds = configEntrantIds config
    matchCount = length plannedMatches

-- | How a command derives the setup, seeds included, of each final bot run of
-- a planned match. The parent derives them and sends each child only its own.
type RunSetups = PlannedMatch -> BotPosition -> FinalRunSetup

-- | The tournament's rule: a match's seeds come from its entrants' IDs and
-- its repetition ('Match.tournamentRunSetup'), or with shared seeds from its
-- repetition alone, so they do not depend on the match's ID or its place in
-- the list.
tournamentRunSetups :: TournamentConfig -> TournamentSeeds -> RunSetups
tournamentRunSetups config seeds planned =
  tournamentRunSetup
    seeds
    TournamentMatchConfig
      { tournamentMatchKey =
          MatchKey
            { matchKeyEntrantA = entrantIdAt entrantIds (plannedStrategyA planned)
            , matchKeyEntrantB = entrantIdAt entrantIds (plannedStrategyB planned)
            , matchKeyRepetition = plannedRepetition planned
            }
      , tournamentMatchSeeding =
          if configSharedSeeds config then SharedSeeds else IndependentSeeds
      , tournamentMatchStopProbability = configStopProbability config
      , tournamentMatchSimulateCallLimit = configSimulateCallLimit config
      }
  where
    entrantIds = configEntrantIds config

-- | The rule of numbered matches, which the match command shares with the
-- development suite: a match's seeds come from its match ID and the position
-- ('Match.finalRunSetup').
numberedRunSetups :: TournamentConfig -> TournamentSeeds -> RunSetups
numberedRunSetups config seeds planned =
  finalRunSetup
    seeds
    MatchConfig
      { matchId = plannedMatchId planned
      , matchSimulationDepthStopProbability = configStopProbability config
      , matchSimulateCallLimit = configSimulateCallLimit config
      }

-- | Play one match: take both runs' setups from @runSetups@, here in the
-- parent, then perform the two final bot runs in separate child processes.
playMatch
  :: TournamentConfig
  -> RunSetups
  -> [(String, String)]
  -> FilePath
  -> PlannedMatch
  -> IO (Either InfrastructureFailure MatchRecord)
playMatch config runSetups environment executable planned = do
  let runFor acting opponent position =
        runFinalBotProcess
          (configRunTimeoutSeconds config)
          environment
          executable
          acting
          opponent
          (runSetups planned position)
  runA <- runFor (plannedStrategyA planned) (plannedStrategyB planned) BotA
  case runA of
    Left diagnostics -> pure (Left diagnostics)
    Right (outcomeA, callsA, runtimeA) -> do
      runB <- runFor (plannedStrategyB planned) (plannedStrategyA planned) BotB
      pure $ do
        (outcomeB, callsB, runtimeB) <- runB
        pure
          MatchRecord
            { recordMatch =
                CompletedMatch
                  { completedPlan = planned
                  , completedOutcomeA = outcomeA
                  , completedOutcomeB = outcomeB
                  }
            , recordSimulateCallsA = callsA
            , recordSimulateCallsB = callsB
            , recordRuntimeMillisecondsA = runtimeA
            , recordRuntimeMillisecondsB = runtimeB
            }

-- | Perform one final bot run in a fresh child process and classify its
-- outcome. The request travels on standard input, so the run's derived seeds
-- never appear in a process argument list. Returns the outcome, the simulate
-- calls the child reported, and the elapsed wall-clock time.
runFinalBotProcess
  :: Int
  -> [(String, String)]
  -> FilePath
  -> Int
  -> Int
  -> FinalRunSetup
  -> IO (Either InfrastructureFailure (RunOutcome, Maybe Int, Integer))
runFinalBotProcess timeoutSeconds environment executable acting opponent setup = do
  let request = BS8.pack (renderRunRequest acting opponent setup ++ "\n")
  started <- getMonotonicTimeNSec
  result <-
    runCapturedProcessWithInput
      (Just request)
      timeoutSeconds
      (takeDirectory executable)
      environment
      executable
      []
  finished <- getMonotonicTimeNSec
  let elapsedMilliseconds = toInteger ((finished - started) `div` 1000000)
  pure
    ( fmap
        (\(outcome, calls) -> (outcome, calls, elapsedMilliseconds))
        (classifyRun result)
    )

-- | Map a child process result to a run outcome and the run's simulate calls,
-- when the child reported them. A run over the simulate-call or memory limit,
-- a timeout, or an abnormal exit is a failed run, which scoring counts as
-- defection. A normal exit without a valid response means the runner itself
-- is broken, which stops the tournament instead of being charged to a bot.
classifyRun :: ProcessResult -> Either InfrastructureFailure (RunOutcome, Maybe Int)
classifyRun (ProcessExceededTime _ _) = Right (RunFailed RunTimedOut, Nothing)
-- The child normally reports a run over the memory limit itself; this exit
-- code means the heap ran out before it could.
classifyRun (ProcessCompleted (ExitFailure code) _ _)
  | code == heapExhaustedExitCode = Right (RunFailed RunExceededMemory, Nothing)
classifyRun (ProcessCompleted (ExitFailure code) _ standardError) =
  Right (RunFailed (RunCrashed code (oneLineExcerpt (capturedBytes standardError))), Nothing)
classifyRun (ProcessCompleted ExitSuccess standardOutput standardError) =
  case parseRunResponse standardOutput of
    Left message -> Left (message : compilerDiagnostics standardOutput standardError)
    Right outcome -> Right outcome

-- | Read the child's one response line (see 'TournamentChild').
parseRunResponse :: CapturedOutput -> Either String (RunOutcome, Maybe Int)
parseRunResponse CapturedOutput {capturedBytes, capturedWasTruncated}
  | capturedWasTruncated = Left "the tournament runner's output exceeded 1 MiB"
  | otherwise =
      case lines (decodeLenient capturedBytes) of
        [line] ->
          case stripPrefix "OSGT_RUN_V3 " line of
            Just response
              | Just message <- stripPrefix "error " response ->
                  Right (RunFailed (RunRaisedException message), Nothing)
              | Just message <- stripPrefix "bad_request " response ->
                  Left ("the tournament runner refused its request: " ++ message)
              | otherwise ->
                  case words response of
                    ["ok", "C", callsText] -> withCalls (RunCompleted C) callsText
                    ["ok", "D", callsText] -> withCalls (RunCompleted D) callsText
                    ["simulation_limit", callsText] ->
                      withCalls (RunFailed RunExceededSimulateCalls) callsText
                    ["memory_limit"] -> Right (RunFailed RunExceededMemory, Nothing)
                    _ -> Left malformed
            Nothing -> Left malformed
        _ -> Left malformed
  where
    malformed = "the tournament runner returned malformed output"
    withCalls outcome callsText =
      case readMaybe callsText of
        Just calls | calls >= 0 -> Right (outcome, Just calls)
        _ -> Left malformed

oneLineExcerpt :: BS.ByteString -> String
oneLineExcerpt =
  map (\character -> if isControl character then ' ' else character)
    . take 500
    . decodeLenient

decodeLenient :: BS.ByteString -> String
decodeLenient = T.unpack . TE.decodeUtf8With TEE.lenientDecode

configuredReport :: TournamentConfig -> TournamentReport
configuredReport config =
  TournamentReport
    { reportStatus = TournamentError
    , reportConfig = Just config
    , reportCompilations = []
    , reportMatches = Nothing
    , reportDiagnostics = []
    , reportFailure = Nothing
    , reportCodeVersion = Nothing
    }

configuredErrorReport :: TournamentConfig -> String -> [String] -> TournamentReport
configuredErrorReport config phase diagnostics =
  (configuredReport config)
    { reportDiagnostics = diagnostics
    , reportFailure = Just (FailureContext phase Nothing)
    }

-- | A report for a failure before the configuration could be read.
tournamentErrorReport :: String -> [String] -> TournamentReport
tournamentErrorReport phase diagnostics =
  TournamentReport
    { reportStatus = TournamentError
    , reportConfig = Nothing
    , reportCompilations = []
    , reportMatches = Nothing
    , reportDiagnostics = diagnostics
    , reportFailure = Just (FailureContext phase Nothing)
    , reportCodeVersion = Nothing
    }

encodeTournamentReport :: TournamentReport -> ByteString
encodeTournamentReport = encode

-- | Exit code 1 means a strategy failed to compile; every other failure of
-- the command uses 2, as in the @baselines@ command. Failed bot runs are
-- results, not command failures.
tournamentExitCode :: TournamentReport -> ExitCode
tournamentExitCode report =
  case reportStatus report of
    TournamentOk -> ExitSuccess
    TournamentCompileError -> ExitFailure 1
    TournamentError -> ExitFailure 2

instance ToJSON TournamentReport where
  toJSON TournamentReport {reportStatus, reportConfig, reportCompilations, reportMatches, reportDiagnostics, reportFailure, reportCodeVersion} =
    object
      ( [ "status" .= statusText reportStatus
        , "compiler" .= ("ghc-" ++ showVersion checkerCompilerVersion)
        , "randomness_format_version" .= randomnessFormatVersion
        , "code_version" .= fmap codeVersionValue reportCodeVersion
        ]
          ++ maybe [] configuredFields reportConfig
          ++ [ "completed_matches" .= maybe 0 length reportMatches
             , "strategies" .= map compilationValue reportCompilations
             ]
          ++ resultsField
          ++ identicalPlayField
          ++ ["diagnostics" .= reportDiagnostics]
          ++ maybe [] (\failure -> ["failure" .= failureValue failure]) reportFailure
      )
    where
      configuredFields config =
        [ "settings" .= settingsValue config
        , "planned_matches" .= length (configuredMatchList config)
        , "baselines"
            .= (if configIncludeBaselines config then baselineEntrantIds else [])
        ]
      resultsField =
        case (reportConfig, reportMatches) of
          (Just config, Just records) ->
            ["results" .= resultsValue (configEntrantIds config) records]
          _ -> []
      -- Only shared seeds make identical play visible, and only a complete
      -- tournament shows every run that the grouping compares.
      identicalPlayField =
        case reportConfig of
          Just config
            | configSharedSeeds config ->
                [ "identical_play_groups"
                    .= case (reportStatus, reportMatches) of
                      (TournamentOk, Just records) ->
                        toJSON (identicalPlayGroupIds (configEntrantIds config) records)
                      _ -> Null
                ]
          _ -> []

codeVersionValue :: CodeVersion -> Value
codeVersionValue CodeVersion {versionCommit, versionUncommittedChanges} =
  object
    [ "git_commit" .= versionCommit
    , "uncommitted_changes" .= versionUncommittedChanges
    ]

-- | The groups of 'Tournament.identicalPlayGroups', by entrant ID.
identicalPlayGroupIds :: [String] -> [MatchRecord] -> [[String]]
identicalPlayGroupIds entrantIds records =
  map
    (map (entrantIdAt entrantIds))
    ( identicalPlayGroups
        (length entrantIds)
        [ (recordMatch record, recordSimulateCallsA record, recordSimulateCallsB record)
        | record <- records
        ]
    )

settingsValue :: TournamentConfig -> Value
settingsValue config =
  object
    [ "repetitions_per_pair" .= configRepetitionsPerPair config
    , "simulation_depth_stop_probability" .= rationalText (configStopProbability config)
    , "simulate_call_limit" .= configSimulateCallLimit config
    , "include_self_play" .= configIncludeSelfPlay config
    , "include_baselines" .= configIncludeBaselines config
    , "shared_seeds" .= configSharedSeeds config
    , "run_timeout_seconds" .= configRunTimeoutSeconds config
    , "run_memory_limit_megabytes" .= configRunMemoryLimitMegabytes config
    , "failed_run_scored_as" .= ("defect" :: String)
    ]

compilationValue :: StrategyCompilation -> Value
compilationValue StrategyCompilation {compilationEntry, compilationSourceHash, compilationResult} =
  object
    [ "id" .= strategyId compilationEntry
    , "path" .= strategyConfiguredPath compilationEntry
    , "source_sha256" .= compilationSourceHash
    , "compile_status" .= validationStatusText (validationStatus compilationResult)
    , "compile_diagnostics" .= validationDiagnostics compilationResult
    ]

-- | One result per entrant, in position order: the strategies in
-- configuration order, then any baselines.
resultsValue :: [String] -> [MatchRecord] -> Value
resultsValue entrantIds records =
  toJSON
    ( zipWith
        strategyResultValue
        entrantIds
        (summarizeStrategies (length entrantIds) (map recordMatch records))
    )

strategyResultValue :: String -> StrategySummary -> Value
strategyResultValue entrantId summary =
  object
    [ "id" .= entrantId
    , "matches" .= summaryMatches summary
    , "runs" .= summaryRuns summary
    , "total_payoff" .= (fromRational (summaryTotalPayoff summary) :: Double)
    , "mean_payoff" .= meanPayoff
    , "runs_by_outcome"
        .= object
          [ "cooperate" .= summaryCooperatedRuns summary
          , "defect" .= summaryDefectedRuns summary
          , "error" .= summaryErrorRuns summary
          , "simulation_limit" .= summarySimulationLimitRuns summary
          , "memory_limit" .= summaryMemoryLimitRuns summary
          , "timeout" .= summaryTimeoutRuns summary
          , "crashed" .= summaryCrashedRuns summary
          ]
    ]
  where
    meanPayoff
      | summaryMatches summary == 0 = Null
      | otherwise =
          toJSON
            ( fromRational
                (summaryTotalPayoff summary / fromIntegral (summaryMatches summary))
                :: Double
            )

failureValue :: FailureContext -> Value
failureValue FailureContext {failurePhase, failureMatchId} =
  object
    ( ["phase" .= failurePhase]
        ++ maybe [] (\(MatchId identifier) -> ["match_id" .= identifier]) failureMatchId
    )

plannedMatchValue :: [String] -> PlannedMatch -> Value
plannedMatchValue entrantIds planned =
  object
    [ "match_id" .= matchIdentifier (plannedMatchId planned)
    , "repetition" .= plannedRepetition planned
    , "strategy_a_id" .= entrantIdAt entrantIds (plannedStrategyA planned)
    , "strategy_b_id" .= entrantIdAt entrantIds (plannedStrategyB planned)
    ]

-- | One line of @matches.jsonl@. @action_x@ is what the run returned, or null
-- when it failed; @scored_action_x@ is the action used for payoffs, so the
-- failure-as-defection rule stays visible in every row.
matchRecordValue :: [String] -> MatchRecord -> Value
matchRecordValue entrantIds MatchRecord {recordMatch, recordSimulateCallsA, recordSimulateCallsB, recordRuntimeMillisecondsA, recordRuntimeMillisecondsB} =
  object
    ( [ "match_id" .= matchIdentifier (plannedMatchId planned)
      , "repetition" .= plannedRepetition planned
      , "strategy_a_id" .= entrantIdAt entrantIds (plannedStrategyA planned)
      , "strategy_b_id" .= entrantIdAt entrantIds (plannedStrategyB planned)
      ]
        ++ runFields "a" (completedOutcomeA recordMatch) payoffA recordSimulateCallsA recordRuntimeMillisecondsA
        ++ runFields "b" (completedOutcomeB recordMatch) payoffB recordSimulateCallsB recordRuntimeMillisecondsB
    )
  where
    planned = completedPlan recordMatch
    (payoffA, payoffB) = scoredPayoffs recordMatch
    runFields suffix outcome payoffValue simulateCalls runtime =
      [ fieldName "status" suffix .= runStatusText outcome
      , fieldName "action" suffix .= returnedActionValue outcome
      , fieldName "scored_action" suffix .= actionText (scoredAction outcome)
      , fieldName "payoff" suffix .= payoffValue
      , fieldName "simulate_calls" suffix .= simulateCalls
      , fieldName "runtime_ms" suffix .= runtime
      , fieldName "failure_detail" suffix .= failureDetail outcome
      ]
    fieldName base suffix = Key.fromString (base ++ "_" ++ suffix)

returnedActionValue :: RunOutcome -> Value
returnedActionValue (RunCompleted action) = toJSON (actionText action)
returnedActionValue (RunFailed _) = Null

failureDetail :: RunOutcome -> Maybe String
failureDetail (RunCompleted _) = Nothing
failureDetail (RunFailed (RunRaisedException message)) = Just message
failureDetail (RunFailed RunExceededSimulateCalls) = Nothing
failureDetail (RunFailed RunExceededMemory) = Nothing
failureDetail (RunFailed RunTimedOut) = Nothing
failureDetail (RunFailed (RunCrashed code errorOutput)) =
  Just ("exit code " ++ show code ++ "; stderr: " ++ errorOutput)

runStatusText :: RunOutcome -> String
runStatusText (RunCompleted _) = "ok"
runStatusText (RunFailed (RunRaisedException _)) = "error"
runStatusText (RunFailed RunExceededSimulateCalls) = "simulation_limit"
runStatusText (RunFailed RunExceededMemory) = "memory_limit"
runStatusText (RunFailed RunTimedOut) = "timeout"
runStatusText (RunFailed (RunCrashed _ _)) = "crashed"

entrantIdAt :: [String] -> Int -> String
entrantIdAt entrantIds index = entrantIds !! index

matchIdentifier :: MatchId -> Integer
matchIdentifier (MatchId identifier) = toInteger identifier

statusText :: TournamentStatus -> String
statusText TournamentOk = "ok"
statusText TournamentCompileError = "compile_error"
statusText TournamentError = "error"

validationStatusText :: ValidationStatus -> String
validationStatusText ValidationAccepted = "accepted"
validationStatusText ValidationRejected = "rejected"
validationStatusText ValidationError = "error"
validationStatusText ValidationTimeout = "timeout"

actionText :: Action -> String
actionText C = "cooperate"
actionText D = "defect"
