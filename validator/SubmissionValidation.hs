{-# LANGUAGE CPP #-}
{-# LANGUAGE NamedFieldPuns #-}

module SubmissionValidation
  ( CapturedOutput (..)
  , CompilerMode (..)
  , PreparedSubmission (..)
  , ProcessResult (..)
  , Toolchain (..)
  , ValidationResult (..)
  , ValidationStatus (..)
  , checkerCompilerVersion
  , checkSubmissionSource
  , classifyCompilation
  , compilerDiagnostics
  , discoverBuildToolchain
  , findProjectRoot
  , prepareSubmission
  , runCapturedProcess
  , runCapturedProcessWithInput
  , runCompiler
  , runnerCompilerArguments
  , runnerMemoryLimitArguments
  , heapExhaustedExitCode
  , sanitizedEnvironment
  , submissionWrapperSource
  , validateSubmission
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (withAsync, wait)
import Control.Exception (IOException, onException, try)
import Control.Monad (filterM, unless, when)
import Data.ByteString (ByteString)
import qualified Data.ByteString as BS
import Data.Char (isSpace, toLower)
import Data.List (intercalate, isPrefixOf, nub)
import Data.Maybe (mapMaybe)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.Encoding.Error as TEE
import Data.Version (Version, makeVersion, showVersion)
import SubmissionPragmas (checkSourcePragmas)
import System.Directory
  ( canonicalizePath
  , createDirectory
  , doesDirectoryExist
  , doesFileExist
  , findExecutable
  , getDirectoryContents
  , makeAbsolute
  )
import System.Environment (getEnvironment, getExecutablePath)
import System.Exit (ExitCode (..))
import System.FilePath
  ( (</>)
  , isAbsolute
  , takeDirectory
  , takeExtension
  )
import System.Info
  ( compilerName
  , compilerVersion
#if MIN_VERSION_base(4,15,0)
  , fullCompilerVersion
#endif
  )
import System.IO
  ( Handle
  , IOMode (ReadMode)
  , hClose
  , withBinaryFile
  )
import System.IO.Error (isDoesNotExistError)
import System.IO.Temp (withSystemTempDirectory)
import System.Posix.Signals (sigKILL, signalProcessGroup)
import System.Posix.Types (ProcessGroupID)
import System.Process
  ( CreateProcess (..)
  , ProcessHandle
  , StdStream (CreatePipe, Inherit)
  , getPid
  , getProcessExitCode
  , proc
  , waitForProcess
  , withCreateProcess
  )
import System.Timeout (timeout)

data ValidationStatus
  = ValidationAccepted
  | ValidationRejected
  | ValidationError
  | ValidationTimeout
  deriving (Eq, Show)

data ValidationResult = ValidationResult
  { validationStatus :: ValidationStatus
  , validationDiagnostics :: [String]
  }
  deriving (Eq, Show)

data Toolchain = Toolchain
  { toolchainCompiler :: FilePath
  , toolchainStorePackageDb :: FilePath
  , toolchainLocalPackageDb :: FilePath
  , toolchainApiUnitId :: String
  , toolchainRunnerUnitId :: String
  , toolchainBaseUnitId :: String
  }

data PreparedSubmission = PreparedSubmission
  { preparedSourceBytes :: ByteString
  , preparedProjectRoot :: FilePath
  , preparedToolchain :: Toolchain
  }

data CompilerMode
  = TypecheckOnly
  | ObjectCode
  | -- | Object code compiled as the named package unit instead of GHC's
    -- default @main@ unit. Every submission declares @module Submission@, so
    -- the tournament compiles each one as its own unit; their symbols then
    -- differ, and one runner can link all of them.
    ObjectCodeForUnit String
  deriving (Eq, Show)

data ProcessResult
  = ProcessCompleted ExitCode CapturedOutput CapturedOutput
  | ProcessExceededTime CapturedOutput CapturedOutput

data CapturedOutput = CapturedOutput
  { capturedBytes :: ByteString
  , capturedWasTruncated :: Bool
  }

data PackageDescription = PackageDescription
  { packageUnitId :: String
  , packageBaseUnitId :: String
  }

sourceByteLimit :: Int
sourceByteLimit = 1024 * 1024

outputByteLimit :: Int
outputByteLimit = 1024 * 1024

environmentCommandTimeoutSeconds :: Int
environmentCommandTimeoutSeconds = 30

-- | Validate one source file without linking or running it. Check its size and
-- pragmas, then typecheck a generated wrapper against only the approved API.
validateSubmission :: Int -> FilePath -> IO ValidationResult
validateSubmission timeoutSeconds sourcePath = do
  preparation <- prepareSubmission sourcePath
  case preparation of
    Left result -> pure result
    Right PreparedSubmission {preparedSourceBytes, preparedToolchain} ->
      withSystemTempDirectory "osgt-submission-" $ \temporaryDirectory -> do
        BS.writeFile (temporaryDirectory </> "Submission.hs") preparedSourceBytes
        writeFile (temporaryDirectory </> "CheckSubmission.hs") submissionWrapperSource
        submissionResult <-
          runCompiler
            TypecheckOnly
            timeoutSeconds
            temporaryDirectory
            preparedToolchain
            "CheckSubmission.hs"
        classifyCompilation
          TypecheckOnly
          timeoutSeconds
          temporaryDirectory
          preparedToolchain
          submissionResult

-- | Apply every source-level validation rule and locate the exact compiler and
-- packages used by this build. Both validation and executable compilation use
-- this function so their accepted source language cannot drift apart.
prepareSubmission :: FilePath -> IO (Either ValidationResult PreparedSubmission)
prepareSubmission sourcePath = do
  sourceResult <- checkSubmissionSource sourcePath
  case sourceResult of
    Left result -> pure (Left result)
    Right sourceBytes -> do
      projectRoot <- findProjectRoot
      toolchain <- discoverToolchain projectRoot
      pure
        ( Right
            PreparedSubmission
              { preparedSourceBytes = sourceBytes
              , preparedProjectRoot = projectRoot
              , preparedToolchain = toolchain
              }
        )

-- | Apply the source-level rules alone: the @.hs@ extension, the size limit,
-- UTF-8 decoding, and the pragma ban. Return the unchanged source bytes. The
-- tournament checks many files against one toolchain, so it calls this
-- function and 'discoverBuildToolchain' separately.
checkSubmissionSource :: FilePath -> IO (Either ValidationResult ByteString)
checkSubmissionSource sourcePath
  | map toLower (takeExtension sourcePath) /= ".hs" =
      pure
        ( Left
            ( ValidationResult
                ValidationRejected
                ["the submission path must name a .hs file"]
            )
        )
  | otherwise = do
      sourceResult <- readBoundedSource sourcePath
      case sourceResult of
        Left result -> pure (Left result)
        Right (sourceBytes, sourceText) ->
          case checkSourcePragmas sourceText of
            Left message ->
              pure (Left (ValidationResult ValidationRejected [message]))
            Right () -> pure (Right sourceBytes)

-- | Locate this repository's build and the exact compiler and packages it
-- uses, as 'prepareSubmission' does.
discoverBuildToolchain :: IO Toolchain
discoverBuildToolchain = findProjectRoot >>= discoverToolchain

-- | Read at most one byte beyond the source limit, rejecting oversized input
-- without loading it all, and require UTF-8 so pragma scanning is unambiguous.
readBoundedSource :: FilePath -> IO (Either ValidationResult (ByteString, String))
readBoundedSource path = do
  absolutePath <- makeAbsolute path
  readResult <- try $ do
    withBinaryFile absolutePath ReadMode $ \handle ->
      BS.hGet handle (sourceByteLimit + 1)
  case readResult of
    Left exception ->
      pure
        ( Left
            ( ValidationResult
                ValidationError
                ["could not read the submission: " ++ show (exception :: IOException)]
            )
        )
    Right bytes
      | BS.length bytes > sourceByteLimit ->
          pure
            ( Left
                ( ValidationResult
                    ValidationRejected
                    ["the submission exceeds the 1 MiB source limit"]
                )
            )
      | otherwise ->
          case TE.decodeUtf8' bytes of
            Left _ ->
              pure
                ( Left
                    ( ValidationResult
                        ValidationRejected
                        ["the submission is not valid UTF-8"]
                    )
                )
            Right sourceText -> pure (Right (bytes, T.unpack sourceText))

-- | Convert a compiler outcome into a validation result. On compilation failure,
-- compile a known-good bot to distinguish rejection from a broken toolchain.
classifyCompilation
  :: CompilerMode
  -> Int
  -> FilePath
  -> Toolchain
  -> ProcessResult
  -> IO ValidationResult
classifyCompilation compilerMode timeoutSeconds temporaryDirectory toolchain submissionResult =
  case submissionResult of
    ProcessExceededTime standardOutput standardError ->
      pure
        ( ValidationResult
            ValidationTimeout
            ( "GHC exceeded the configured compilation timeout"
                : compilerDiagnostics standardOutput standardError
            )
        )
    ProcessCompleted ExitSuccess standardOutput standardError ->
      pure
        ( ValidationResult
            ValidationAccepted
            (compilerDiagnostics standardOutput standardError)
        )
    ProcessCompleted (ExitFailure _) standardOutput standardError -> do
      let probeDirectory = temporaryDirectory </> "trusted-probe"
      createDirectoryChecked probeDirectory
      writeFile (probeDirectory </> "Submission.hs") trustedProbeSource
      writeFile (probeDirectory </> "CheckSubmission.hs") submissionWrapperSource
      probeResult <-
        runCompiler compilerMode timeoutSeconds probeDirectory toolchain "CheckSubmission.hs"
      case probeResult of
        ProcessCompleted ExitSuccess _ _ ->
          pure
            ( ValidationResult
                ValidationRejected
                (compilerDiagnostics standardOutput standardError)
            )
        ProcessCompleted (ExitFailure _) probeOutput probeError ->
          pure
            ( ValidationResult
                ValidationError
                ( ["the trusted compiler probe failed; the checker environment is broken"]
                    ++ prefixedDiagnostics "submission" standardOutput standardError
                    ++ prefixedDiagnostics "trusted probe" probeOutput probeError
                )
            )
        ProcessExceededTime probeOutput probeError ->
          pure
            ( ValidationResult
                ValidationError
                ( ["the trusted compiler probe timed out; the checker environment is broken"]
                    ++ prefixedDiagnostics "submission" standardOutput standardError
                    ++ prefixedDiagnostics "trusted probe" probeOutput probeError
                )
            )

-- | Create a fresh directory and fail if it already exists, so the trusted probe
-- cannot accidentally reuse files from an earlier compilation.
createDirectoryChecked :: FilePath -> IO ()
createDirectoryChecked path = do
  alreadyExists <- doesDirectoryExist path
  when alreadyExists (ioError (userError ("temporary path already exists: " ++ path)))
  createDirectory path

-- | Locate the checker's own repository by walking upward from its executable.
-- Deliberately ignore the caller's directory, which may contain untrusted files.
findProjectRoot :: IO FilePath
findProjectRoot = do
  executablePath <- getExecutablePath
  -- Only trust the checker's installation/build path. The caller's working
  -- directory can be beside an untrusted submission and may contain a decoy
  -- Cabal project that validation must never load.
  let candidates = ancestors (takeDirectory executablePath)
  roots <- filterM containsProjectFile candidates
  case roots of
    root : _ -> canonicalizePath root
    [] ->
      ioError
        ( userError
            "could not locate osgt-tournament.cabal; run the checker from this repository build"
        )
  where
    containsProjectFile directory =
      doesFileExist (directory </> "osgt-tournament.cabal")

-- | Ask Cabal for the matching compiler and package store, verify the exact GHC
-- version, and locate the built public GameAPI package plus its base dependency.
discoverToolchain :: FilePath -> IO Toolchain
discoverToolchain projectRoot = do
  cabalPath <- requireExecutable "cabal"
  requestedCompiler <- findBuildCompiler
  environment <- sanitizedEnvironment
  cabalResult <-
    runCapturedProcess
      environmentCommandTimeoutSeconds
      projectRoot
      environment
      cabalPath
      [ "-v0"
      , "path"
      , "--with-compiler=" ++ requestedCompiler
      , "--output-format=key-value"
      ]
  cabalOutput <- requireSuccessfulEnvironmentCommand "cabal path" cabalResult
  let fields = parseKeyValueLines (decodeOutput cabalOutput)
      requiredField name =
        case lookup name fields of
          Just value | not (null value) -> pure value
          _ -> ioError (userError ("cabal path did not report " ++ name))
  compilerId <- requiredField "compiler-id"
  compilerPath <- requiredField "compiler-path"
  storePath <- requiredField "compiler-store-path"
  let expectedCompilerId = compilerName ++ "-" ++ showVersion checkerCompilerVersion
  unless (compilerId == expectedCompilerId) $
    ioError
      ( userError
          ( "checker/compiler mismatch: checker uses "
              ++ expectedCompilerId
              ++ ", but cabal selected "
              ++ compilerId
          )
      )
  unless (isAbsolute compilerPath) $
    ioError (userError "cabal reported a non-absolute compiler path")
  compilerExists <- doesFileExist compilerPath
  unless compilerExists $
    ioError (userError ("the selected compiler does not exist: " ++ compilerPath))
  compilerVersionResult <-
    runCapturedProcess
      environmentCommandTimeoutSeconds
      projectRoot
      environment
      compilerPath
      ["--numeric-version"]
  versionOutput <-
    requireSuccessfulEnvironmentCommand "GHC version check" compilerVersionResult
  let reportedVersion = trim (decodeOutput versionOutput)
      expectedVersion = showVersion checkerCompilerVersion
  unless (reportedVersion == expectedVersion) $
    ioError
      ( userError
          ( "selected GHC reports version "
              ++ reportedVersion
              ++ ", expected "
              ++ expectedVersion
          )
      )
  let storePackageDb = storePath </> "package.db"
  storeExists <- doesDirectoryExist storePackageDb
  unless storeExists $
    ioError (userError ("compiler store package database is missing: " ++ storePackageDb))
  executablePath <- getExecutablePath
  let packageDbCandidates =
        nub
          ( [ directory </> "packagedb" </> compilerId
            | directory <- ancestors (takeDirectory executablePath)
            ]
              ++ [projectRoot </> "dist-newstyle" </> "packagedb" </> compilerId]
          )
  localPackage <- findPublicPackage packageDbCandidates
  runnerUnitId <- findRunnerInternalPackage (fst localPackage)
  pure
    Toolchain
      { toolchainCompiler = compilerPath
      , toolchainStorePackageDb = storePackageDb
      , toolchainLocalPackageDb = fst localPackage
      , toolchainApiUnitId = packageUnitId (snd localPackage)
      , toolchainRunnerUnitId = runnerUnitId
      , toolchainBaseUnitId = packageBaseUnitId (snd localPackage)
      }

-- | Search candidate package databases for exactly one exposed GameAPI package,
-- returning its database and the exact package identifiers GHC must expose.
findPublicPackage :: [FilePath] -> IO (FilePath, PackageDescription)
findPublicPackage candidates = do
  existingCandidates <- filterM doesDirectoryExist candidates
  search existingCandidates
  where
    search [] =
      ioError
        ( userError
            "could not find the Cabal package database containing the public GameAPI library"
        )
    search (packageDb : rest) = do
      descriptions <- readPublicDescriptions packageDb
      case descriptions of
        [] -> search rest
        [description] -> pure (packageDb, description)
        _ ->
          ioError
            ( userError
                ("multiple public GameAPI packages found in " ++ packageDb)
            )

-- | Scan one GHC package database and retain registrations for the public
-- GameAPI library.
readPublicDescriptions :: FilePath -> IO [PackageDescription]
readPublicDescriptions packageDb = do
  entries <- getDirectoryContents packageDb
  let configurationFiles =
        [ packageDb </> entry
        | entry <- entries
        , map toLower (takeExtension entry) == ".conf"
        ]
  mapMaybe id <$> mapM readPublicDescription configurationFiles

-- | Find the private runner sublibrary in the same package database as the
-- public API. Submitted modules are never compiled with this unit exposed.
findRunnerInternalPackage :: FilePath -> IO String
findRunnerInternalPackage packageDb = do
  entries <- getDirectoryContents packageDb
  let configurationFiles =
        [ packageDb </> entry
        | entry <- entries
        , map toLower (takeExtension entry) == ".conf"
        ]
  unitIds <- mapMaybe id <$> mapM readRunnerInternalUnitId configurationFiles
  case unitIds of
    [unitId] -> pure unitId
    [] ->
      ioError
        ( userError
            "could not find the Cabal package registration for runner-internal"
        )
    _ ->
      ioError
        ( userError
            ("multiple runner-internal packages found in " ++ packageDb)
        )

readRunnerInternalUnitId :: FilePath -> IO (Maybe String)
readRunnerInternalUnitId path = do
  contents <- decodeOutput <$> BS.readFile path
  let fields = parseCabalFields contents
      field name = lookup name fields
      isRunnerInternal =
        field "package-name" == Just "osgt-tournament"
          && field "lib-name" == Just "runner-internal"
  if isRunnerInternal
    then Just <$> requireConfigurationField path "id" fields
    else pure Nothing

-- | Parse one installed-package registration. For the exposed GameAPI library,
-- extract its unit identifier and its single exact base dependency.
readPublicDescription :: FilePath -> IO (Maybe PackageDescription)
readPublicDescription path = do
  contents <- decodeOutput <$> BS.readFile path
  let fields = parseCabalFields contents
      field name = lookup name fields
      isPublicApi =
        field "name" == Just "osgt-tournament"
          && field "exposed" == Just "True"
          && maybe False ("GameAPI" `elem`) (words <$> field "exposed-modules")
  if not isPublicApi
    then pure Nothing
    else do
      unitId <- requireConfigurationField path "id" fields
      dependencies <- words <$> requireConfigurationField path "depends" fields
      case filter ("base-" `isPrefixOf`) dependencies of
        [baseUnitId] ->
          pure
            ( Just
                PackageDescription
                  { packageUnitId = unitId
                  , packageBaseUnitId = baseUnitId
                  }
            )
        _ ->
          ioError
            ( userError
                ("could not identify one exact base dependency in " ++ path)
            )

requireConfigurationField
  :: FilePath
  -> String
  -> [(String, String)]
  -> IO String
requireConfigurationField path name fields =
  case lookup name fields of
    Just value | not (null value) -> pure value
    _ -> ioError (userError ("missing " ++ name ++ " field in " ++ path))

-- | Parse the simple key-value report produced by `cabal path` during
-- toolchain discovery.
parseKeyValueLines :: String -> [(String, String)]
parseKeyValueLines = mapMaybe parseLine . lines
  where
    parseLine line =
      case break (== ':') line of
        (name, ':' : value) -> Just (trim name, trim value)
        _ -> Nothing

-- | Parse the colon-separated, possibly continued fields used in GHC package
-- registration files.
parseCabalFields :: String -> [(String, String)]
parseCabalFields = reverse . finish . foldl addLine (Nothing, []) . lines
  where
    addLine (current, completed) [] = (current, completed)
    addLine (current, completed) line@(firstCharacter : _)
      | isSpace firstCharacter =
          case current of
            Nothing -> (Nothing, completed)
            Just (name, value) ->
              (Just (name, appendWords value (trim line)), completed)
      | otherwise =
          case break (== ':') line of
            (name, ':' : value) ->
              (Just (trim name, trim value), maybe completed (: completed) current)
            _ -> (Nothing, maybe completed (: completed) current)
    finish (current, completed) = maybe completed (: completed) current
    appendWords "" right = right
    appendWords left "" = left
    appendWords left right = left ++ " " ++ right

-- | Compile the submission wrapper with Safe Haskell and only the exact
-- approved GameAPI and base packages. Object-code mode changes only the final
-- GHC phase; all source restrictions remain identical to validation.
runCompiler
  :: CompilerMode
  -> Int
  -> FilePath
  -> Toolchain
  -> FilePath
  -> IO ProcessResult
runCompiler compilerMode timeoutSeconds workingDirectory Toolchain {toolchainCompiler, toolchainStorePackageDb, toolchainLocalPackageDb, toolchainApiUnitId, toolchainBaseUnitId} sourceFile = do
  environment <- sanitizedEnvironment
  runCapturedProcess
    timeoutSeconds
    workingDirectory
    environment
    toolchainCompiler
    ( [ "-package-env=-"
      , "-clear-package-db"
      , "-global-package-db"
      , "-package-db"
      , toolchainStorePackageDb
      , "-package-db"
      , toolchainLocalPackageDb
      , "-hide-all-packages"
      , "-trust"
      , "base"
      -- Trusting by package name also covers the private sublibraries that
      -- GameAPI's implementation lives in. But -trust also exposes one unit
      -- with that name. All of this package's libraries share the name
      -- osgt-tournament, and GHC chooses among them by package-database
      -- order, which a rebuild can change. That choice can be
      -- runner-internal, making Strategy's hidden constructors importable.
      -- Hide every unit of that name again, then expose the exact permitted
      -- units by ID; GHC applies these flags in order.
      , "-trust"
      , "osgt-tournament"
      , "-hide-package"
      , "osgt-tournament"
      ]
        ++ ghcInternalPackageArguments
        ++ [ "-package-id"
           , toolchainBaseUnitId
           , "-package-id"
           , toolchainApiUnitId
           , "-XHaskell2010"
           , "-XSafe"
           , "-fpackage-trust"
           , "-fno-defer-type-errors"
           , "-fno-defer-typed-holes"
           , "-fno-defer-out-of-scope-variables"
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
           , "--make"
           , "-fforce-recomp"
           , "-Wall"
           , "-Wwarn"
           , "-v0"
           , sourceFile
           ]
        ++ compilerModeArguments compilerMode
    )

compilerModeArguments :: CompilerMode -> [String]
compilerModeArguments TypecheckOnly =
  [ "-fno-code" -- tells GHC to perform the checks but skip generating machine code and all later stages
  , "-fno-write-interface"
  ]
compilerModeArguments ObjectCode = ["-fobject-code", "-no-link"]
compilerModeArguments (ObjectCodeForUnit unitId) =
  ["-fobject-code", "-no-link", "-this-unit-id", unitId]

-- | Expose the exact package units needed by a runner's Main. These arguments
-- include runner-internal and must never be used to compile submission source.
-- | Link options that cap the heap of every process started from a runner
-- executable at the given number of megabytes. When a bot run would go over
-- the cap, GHC's runtime throws 'HeapOverflow' to the main thread, and the
-- runner reports the run as over the memory limit. The cap covers stack
-- chunks too, because GHC allocates them on the heap.
runnerMemoryLimitArguments :: Int -> [String]
runnerMemoryLimitArguments megabytes =
  ["-with-rtsopts=-M" ++ show megabytes ++ "m"]

-- | The exit code of a GHC program whose heap ran out without the program
-- handling 'HeapOverflow', for example because the memory stayed reachable
-- while it tried to report the failure.
heapExhaustedExitCode :: Int
heapExhaustedExitCode = 251

runnerCompilerArguments :: Toolchain -> [String]
runnerCompilerArguments Toolchain {toolchainStorePackageDb, toolchainLocalPackageDb, toolchainBaseUnitId, toolchainApiUnitId, toolchainRunnerUnitId} =
  [ "-package-env=-" -- Do not read a "package environment file"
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
  , toolchainApiUnitId
  , "-package-id"
  , toolchainRunnerUnitId
  ]

-- | GHC 9.10 moved base's implementation into ghc-internal. Trust that
-- dependency for Safe Haskell, then hide it again because -trust also exposes
-- a package. (prevents submissions from importing GHC.Internal.*.)
ghcInternalPackageArguments :: [String]
ghcInternalPackageArguments
  | compilerVersion >= makeVersion [9, 10] =
      [ "-trust"
      , "ghc-internal"
      , "-hide-package"
      , "ghc-internal"
      ]
  | otherwise = []

-- | Run a command in its own process group, draining both output streams while
-- it runs. When the command exits or the configured timeout expires, kill the
-- whole group, so no process the command started (such as a linker launched by
-- GHC) keeps running or holds the output pipes open. A process that
-- deliberately leaves the group escapes this cleanup.
runCapturedProcess
  :: Int
  -> FilePath
  -> [(String, String)]
  -> FilePath
  -> [String]
  -> IO ProcessResult
runCapturedProcess = runCapturedProcessWithInput Nothing

-- | Like 'runCapturedProcess', but when given bytes, write them to the
-- command's standard input and then close it; the time limit includes this
-- write. Without bytes the command inherits standard input.
runCapturedProcessWithInput
  :: Maybe ByteString
  -> Int
  -> FilePath
  -> [(String, String)]
  -> FilePath
  -> [String]
  -> IO ProcessResult
runCapturedProcessWithInput input timeoutSeconds workingDirectory environment executable arguments =
  withCreateProcess processConfiguration $ \standardInput standardOutput standardError processHandle ->
    case (standardOutput, standardError) of
      (Just outputHandle, Just errorHandle) -> do
        processGroup <- requireProcessGroup processHandle
        captureUntilExit processGroup processHandle standardInput outputHandle errorHandle
          `onException` killProcessGroup processGroup
      _ -> ioError (userError "failed to create pipes for compiler output")
  where
    processConfiguration =
      (proc executable arguments)
        { cwd = Just workingDirectory
        , env = Just environment
        , std_in = maybe Inherit (const CreatePipe) input
        , std_out = CreatePipe
        , std_err = CreatePipe
        , create_group = True
        }
    supplyInput inputHandle =
      case (input, inputHandle) of
        (Nothing, _) -> pure ()
        (Just bytes, Just handle) -> writeInput handle bytes
        (Just _, Nothing) ->
          ioError (userError "failed to create a pipe for process input")
    captureUntilExit processGroup processHandle inputHandle outputHandle errorHandle =
      withAsync (captureHandle outputHandle) $ \outputReader ->
        withAsync (captureHandle errorHandle) $ \errorReader -> do
          exitCode <-
            timeout
              (secondsToMicroseconds timeoutSeconds)
              (supplyInput inputHandle >> pollForProcessExit processHandle)
          killProcessGroup processGroup
          case exitCode of
            Just completedExitCode -> do
              output <- wait outputReader
              errors <- wait errorReader
              pure (ProcessCompleted completedExitCode output errors)
            Nothing -> do
              _ <- waitForProcess processHandle
              output <- wait outputReader
              errors <- wait errorReader
              pure (ProcessExceededTime output errors)

-- | Write a command's input, then close the pipe so the command sees the end
-- of its input. A command that exits without reading closes the pipe first;
-- the resulting write error is ignored, because the command's exit status
-- already reports what happened.
writeInput :: Handle -> ByteString -> IO ()
writeInput handle bytes = do
  _ <- try (BS.hPut handle bytes) :: IO (Either IOException ())
  _ <- try (hClose handle) :: IO (Either IOException ())
  pure ()

-- With create_group, the child leads a new process group whose ID is the
-- child's process ID.
requireProcessGroup :: ProcessHandle -> IO ProcessGroupID
requireProcessGroup processHandle = do
  processId <- getPid processHandle
  case processId of
    Just pid -> pure pid
    Nothing -> ioError (userError "could not identify the child process group")

-- | Send SIGKILL to every process in the group. A group whose processes have
-- all exited no longer exists; that is the usual case after a clean exit.
killProcessGroup :: ProcessGroupID -> IO ()
killProcessGroup processGroup = do
  outcome <- try (signalProcessGroup sigKILL processGroup)
  case outcome of
    Left exception
      | isDoesNotExistError exception -> pure ()
      | otherwise -> ioError exception
    Right () -> pure ()

-- Waiting directly for a CPU-bound child would block the non-threaded runtime
-- and prevent 'timeout' from firing. Polling keeps the wait interruptible.
pollForProcessExit :: ProcessHandle -> IO ExitCode
pollForProcessExit processHandle = do
  exitCode <- getProcessExitCode processHandle
  case exitCode of
    Just completedExitCode -> pure completedExitCode
    Nothing -> do
      threadDelay 10000
      pollForProcessExit processHandle

-- | Drain a process pipe to EOF so the child cannot block, retaining only the
-- first 1 MiB and recording whether later output was discarded.
captureHandle :: Handle -> IO CapturedOutput
captureHandle handle = go [] 0 False
  where
    go chunks keptBytes wasTruncated = do
      chunk <- BS.hGetSome handle 32768
      if BS.null chunk
        then
          pure
            CapturedOutput
              { capturedBytes = BS.concat (reverse chunks)
              , capturedWasTruncated = wasTruncated
              }
        else do
          let remaining = outputByteLimit - keptBytes
              keptChunk = BS.take (max 0 remaining) chunk
              nextChunks =
                if BS.null keptChunk then chunks else keptChunk : chunks
              nextKeptBytes = keptBytes + BS.length keptChunk
              nextWasTruncated =
                wasTruncated || BS.length keptChunk < BS.length chunk
          go nextChunks nextKeptBytes nextWasTruncated

-- | Return the command's stdout on success.
-- Otherwise, stop validation and report why the command failed.
requireSuccessfulEnvironmentCommand :: String -> ProcessResult -> IO ByteString
requireSuccessfulEnvironmentCommand label result =
  case result of
    ProcessCompleted ExitSuccess standardOutput _ ->
      pure (capturedBytes standardOutput)
    ProcessCompleted (ExitFailure code) standardOutput standardError ->
      ioError
        ( userError
            ( label
                ++ " failed with exit code "
                ++ show code
                ++ diagnosticSuffix standardOutput standardError
            )
        )
    ProcessExceededTime standardOutput standardError ->
      ioError
        ( userError
            (label ++ " timed out" ++ diagnosticSuffix standardOutput standardError)
        )

-- Add any captured setup-command output to the exception message that explains
-- why validator initialization failed.
diagnosticSuffix :: CapturedOutput -> CapturedOutput -> String
diagnosticSuffix standardOutput standardError =
  case compilerDiagnostics standardOutput standardError of
    [] -> ""
    diagnostics -> ": " ++ intercalate " | " diagnostics

-- | Convert captured compiler output into diagnostic lines, reporting stderr
-- first and preserving an explicit marker when either stream was truncated.
compilerDiagnostics :: CapturedOutput -> CapturedOutput -> [String]
compilerDiagnostics standardOutput standardError =
  streamDiagnostics "stderr" standardError
    ++ streamDiagnostics "stdout" standardOutput

-- Label diagnostics so an environment error can distinguish the submitted
-- compile from the known-good probe compile.
prefixedDiagnostics
  :: String
  -> CapturedOutput
  -> CapturedOutput
  -> [String]
prefixedDiagnostics label standardOutput standardError =
  map ((label ++ ": ") ++) (compilerDiagnostics standardOutput standardError)

-- | Split one captured stream into nonempty diagnostic lines and append a
-- diagnostic when its retained output reached the limit.
streamDiagnostics :: String -> CapturedOutput -> [String]
streamDiagnostics streamName output =
  filter (not . null) (lines (decodeOutput (capturedBytes output)))
    ++ [ streamName ++ " was truncated after 1 MiB"
       | capturedWasTruncated output
       ]

-- | Decode tool output leniently so malformed diagnostic bytes cannot crash the
-- checker while it is reporting a compilation failure.
decodeOutput :: ByteString -> String
decodeOutput = T.unpack . TE.decodeUtf8With TEE.lenientDecode

-- | Preserve the caller's environment except variables that can inject GHC
-- options, package databases, or runtime-system settings into validation.
sanitizedEnvironment :: IO [(String, String)]
sanitizedEnvironment = do
  environment <- getEnvironment
  pure (filter (not . isGhcOverride . fst) environment)
  where
    isGhcOverride name =
      map toLower name
        `elem` ["ghc_environment", "ghc_package_path", "ghcrts"]

-- Find a required program on PATH and return a normalized absolute path suitable
-- for argument-list process invocation.
requireExecutable :: String -> IO FilePath
requireExecutable name = do
  executable <- findExecutable name
  case executable of
    Nothing -> ioError (userError ("required executable is unavailable: " ++ name))
    Just path -> canonicalizePath path

-- | Prefer a version-suffixed GHC matching the checker build, falling back to
-- the generic ghc executable whose exact version is verified before use.
findBuildCompiler :: IO FilePath
findBuildCompiler = do
  let versionedName = compilerName ++ "-" ++ showVersion checkerCompilerVersion
  versionedCompiler <- findExecutable versionedName
  case versionedCompiler of
    Just path -> canonicalizePath path
    Nothing -> requireExecutable compilerName

-- GHC 9.0 and newer expose the complete patch-level compiler version. Older
-- supported base releases expose only the major/minor API version; their
-- package-database lookup and trusted probe still reject an incompatible GHC.
-- In human terms: for new ones we can get e.g. 9.0.2 but for old ones we can
-- only get 9.0.
checkerCompilerVersion :: Version
#if MIN_VERSION_base(4,15,0)
checkerCompilerVersion = fullCompilerVersion
#else
checkerCompilerVersion = compilerVersion
#endif

-- List a path and each of its parent directories so trusted project metadata
-- can be found relative to the validator executable.
ancestors :: FilePath -> [FilePath]
ancestors path
  | parent == path = [path]
  | otherwise = path : ancestors parent
  where
    parent = takeDirectory path

trim :: String -> String
trim = reverse . dropWhile isSpace . reverse . dropWhile isSpace

secondsToMicroseconds :: Int -> Int
secondsToMicroseconds seconds = seconds * 1000000

-- This generated module forces Submission.submission to be exported and have
-- exactly the public Bot type, while never evaluating the value.
submissionWrapperSource :: String
submissionWrapperSource =
  unlines
    [ "module CheckSubmission where"
    , ""
    , "import GameAPI (Bot)"
    , "import qualified Submission"
    , ""
    , "checkedBot :: Bot"
    , "checkedBot = Submission.submission"
    ]

-- This known-good bot checks whether a failed submission compile was really a
-- source rejection or instead a broken compiler/package environment.
trustedProbeSource :: String
trustedProbeSource =
  unlines
    [ "module Submission (submission) where"
    , ""
    , "import GameAPI (Action (C), Bot, bot)"
    , ""
    , "submission :: Bot"
    , "submission = bot (const (pure C))"
    ]
