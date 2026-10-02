{-# LANGUAGE CPP #-}
{-# LANGUAGE NamedFieldPuns #-}

module SubmissionValidation
  ( ValidationResult (..)
  , ValidationStatus (..)
  , validateSubmission
  ) where

import Control.Concurrent.Async (withAsync, wait)
import Control.Exception (IOException, try)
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
  , os
  )
import System.IO
  ( Handle
  , IOMode (ReadMode)
  , withBinaryFile
  )
import System.IO.Temp (withSystemTempDirectory)
import System.Process
  ( CreateProcess (..)
  , StdStream (CreatePipe)
  , proc
  , terminateProcess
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
  , toolchainPublicUnitId :: String
  , toolchainBaseUnitId :: String
  }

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

validateSubmission :: Int -> FilePath -> IO ValidationResult
validateSubmission timeoutSeconds sourcePath
  | os /= "mingw32" =
      pure
        ( ValidationResult
            ValidationError
            ["submission validation is currently supported on Windows only"]
        )
  | map toLower (takeExtension sourcePath) /= ".hs" =
      pure
        ( ValidationResult
            ValidationRejected
            ["the submission path must name a .hs file"]
        )
  | otherwise = do
      sourceResult <- readBoundedSource sourcePath
      case sourceResult of
        Left result -> pure result
        Right (sourceBytes, sourceText) ->
          case checkSourcePragmas sourceText of
            Left message ->
              pure (ValidationResult ValidationRejected [message])
            Right () -> do
              projectRoot <- findProjectRoot
              toolchain <- discoverToolchain projectRoot
              withSystemTempDirectory "osgt-submission-" $ \temporaryDirectory -> do
                BS.writeFile (temporaryDirectory </> "Submission.hs") sourceBytes
                writeFile (temporaryDirectory </> "CheckSubmission.hs") wrapperSource
                submissionResult <-
                  runCompiler
                    timeoutSeconds
                    temporaryDirectory
                    toolchain
                    "CheckSubmission.hs"
                classifyCompilation timeoutSeconds temporaryDirectory toolchain submissionResult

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

classifyCompilation
  :: Int
  -> FilePath
  -> Toolchain
  -> ProcessResult
  -> IO ValidationResult
classifyCompilation timeoutSeconds temporaryDirectory toolchain submissionResult =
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
      writeFile (probeDirectory </> "CheckSubmission.hs") wrapperSource
      probeResult <-
        runCompiler timeoutSeconds probeDirectory toolchain "CheckSubmission.hs"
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

createDirectoryChecked :: FilePath -> IO ()
createDirectoryChecked path = do
  alreadyExists <- doesDirectoryExist path
  when alreadyExists (ioError (userError ("temporary path already exists: " ++ path)))
  createDirectory path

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
  pure
    Toolchain
      { toolchainCompiler = compilerPath
      , toolchainStorePackageDb = storePackageDb
      , toolchainLocalPackageDb = fst localPackage
      , toolchainPublicUnitId = packageUnitId (snd localPackage)
      , toolchainBaseUnitId = packageBaseUnitId (snd localPackage)
      }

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

readPublicDescriptions :: FilePath -> IO [PackageDescription]
readPublicDescriptions packageDb = do
  entries <- getDirectoryContents packageDb
  let configurationFiles =
        [ packageDb </> entry
        | entry <- entries
        , map toLower (takeExtension entry) == ".conf"
        ]
  mapMaybe id <$> mapM readPublicDescription configurationFiles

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

parseKeyValueLines :: String -> [(String, String)]
parseKeyValueLines = mapMaybe parseLine . lines
  where
    parseLine line =
      case break (== ':') line of
        (name, ':' : value) -> Just (trim name, trim value)
        _ -> Nothing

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

runCompiler :: Int -> FilePath -> Toolchain -> FilePath -> IO ProcessResult
runCompiler timeoutSeconds workingDirectory Toolchain {toolchainCompiler, toolchainStorePackageDb, toolchainLocalPackageDb, toolchainPublicUnitId, toolchainBaseUnitId} sourceFile = do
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
      , "-package-id"
      , toolchainBaseUnitId
      , "-package-id"
      , toolchainPublicUnitId
      , "-trust"
      , "base"
      , "-trust"
      , "osgt-tournament"
      ]
        ++ ghcInternalTrustArguments
        ++ [ "-XHaskell2010"
           , "-XSafe"
           , "-fpackage-trust"
           , "-fno-defer-type-errors"
           , "-fno-defer-typed-holes"
           , "-fno-defer-out-of-scope-variables"
           ]
        ++ deferDiagnosticsArguments
        ++ [ "-i"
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
           , "-fno-code"
           , "-fforce-recomp"
           , "-fno-write-interface"
           , "-Wall"
           , "-Wwarn"
           , "-v0"
           , sourceFile
           ]
    )

ghcInternalTrustArguments :: [String]
ghcInternalTrustArguments
  | compilerVersion >= makeVersion [9, 10] = ["-trust", "ghc-internal"]
  | otherwise = []

deferDiagnosticsArguments :: [String]
deferDiagnosticsArguments
  | compilerVersion >= makeVersion [9, 10] = ["-fno-defer-diagnostics"]
  | otherwise = []

runCapturedProcess
  :: Int
  -> FilePath
  -> [(String, String)]
  -> FilePath
  -> [String]
  -> IO ProcessResult
runCapturedProcess timeoutSeconds workingDirectory environment executable arguments =
  withCreateProcess processConfiguration $ \_ standardOutput standardError processHandle ->
    case (standardOutput, standardError) of
      (Just outputHandle, Just errorHandle) ->
        withAsync (captureHandle outputHandle) $ \outputReader ->
          withAsync (captureHandle errorHandle) $ \errorReader -> do
            exitCode <-
              timeout
                (secondsToMicroseconds timeoutSeconds)
                (waitForProcess processHandle)
            case exitCode of
              Just completedExitCode -> do
                output <- wait outputReader
                errors <- wait errorReader
                pure (ProcessCompleted completedExitCode output errors)
              Nothing -> do
                terminateProcess processHandle
                _ <- waitForProcess processHandle
                output <- wait outputReader
                errors <- wait errorReader
                pure (ProcessExceededTime output errors)
      _ -> ioError (userError "failed to create pipes for compiler output")
  where
    processConfiguration =
      (proc executable arguments)
        { cwd = Just workingDirectory
        , env = Just environment
        , std_out = CreatePipe
        , std_err = CreatePipe
        , use_process_jobs = True
        }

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

diagnosticSuffix :: CapturedOutput -> CapturedOutput -> String
diagnosticSuffix standardOutput standardError =
  case compilerDiagnostics standardOutput standardError of
    [] -> ""
    diagnostics -> ": " ++ intercalate " | " diagnostics

compilerDiagnostics :: CapturedOutput -> CapturedOutput -> [String]
compilerDiagnostics standardOutput standardError =
  streamDiagnostics "stderr" standardError
    ++ streamDiagnostics "stdout" standardOutput

prefixedDiagnostics
  :: String
  -> CapturedOutput
  -> CapturedOutput
  -> [String]
prefixedDiagnostics label standardOutput standardError =
  map ((label ++ ": ") ++) (compilerDiagnostics standardOutput standardError)

streamDiagnostics :: String -> CapturedOutput -> [String]
streamDiagnostics streamName output =
  filter (not . null) (lines (decodeOutput (capturedBytes output)))
    ++ [ streamName ++ " was truncated after 1 MiB"
       | capturedWasTruncated output
       ]

decodeOutput :: ByteString -> String
decodeOutput = T.unpack . TE.decodeUtf8With TEE.lenientDecode

sanitizedEnvironment :: IO [(String, String)]
sanitizedEnvironment = do
  environment <- getEnvironment
  pure (filter (not . isGhcOverride . fst) environment)
  where
    isGhcOverride name =
      map toLower name
        `elem` ["ghc_options", "ghc_environment", "ghc_package_path", "ghcrts"]

requireExecutable :: String -> IO FilePath
requireExecutable name = do
  executable <- findExecutable name
  case executable of
    Nothing -> ioError (userError ("required executable is unavailable: " ++ name))
    Just path -> canonicalizePath path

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
checkerCompilerVersion :: Version
#if MIN_VERSION_base(4,15,0)
checkerCompilerVersion = fullCompilerVersion
#else
checkerCompilerVersion = compilerVersion
#endif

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

wrapperSource :: String
wrapperSource =
  unlines
    [ "module CheckSubmission where"
    , ""
    , "import GameAPI (Bot)"
    , "import qualified Submission"
    , ""
    , "checkedBot :: Bot"
    , "checkedBot = Submission.submission"
    ]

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
