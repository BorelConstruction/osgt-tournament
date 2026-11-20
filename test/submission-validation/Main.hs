{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Exception
  ( SomeException
  , displayException
  , throwIO
  , try
  )
import Control.Monad (forM_, unless, when)
import Data.Aeson (Value (Array, String), eitherDecodeStrict')
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BSC
import Data.Char (isSpace, toUpper)
import Data.Foldable (toList)
import Data.List (intercalate, isInfixOf, isPrefixOf)
import qualified Data.Map.Strict as Map
import Data.Map.Strict (Map)
import Data.Maybe (mapMaybe)
import Data.Ratio (denominator, numerator)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import DevelopmentSuite
  ( developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import Paths_osgt_tournament (getDataFileName)
import System.Directory
  ( copyFile
  , createDirectoryIfMissing
  , doesFileExist
  , findExecutable
  , makeAbsolute
  )
import System.Environment (getEnvironment)
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitFailure)
import System.FilePath ((</>), isAbsolute, takeDirectory, takeFileName)
import System.IO (hPutStrLn, stderr)
import System.IO.Temp (withSystemTempDirectory)
import System.Process
  ( CreateProcess (cwd, env)
  , proc
  , readCreateProcessWithExitCode
  )

data TestContext = TestContext
  { validatorExecutable :: FilePath
  }

data ValidationResult = ValidationResult
  { validationStatus :: Text
  , validationDiagnostics :: [Text]
  , validationExitCode :: ExitCode
  , validationStandardError :: String
  }

main :: IO ()
main = do
  outcome <- try runAllTests
  case outcome of
    Left exception -> do
      hPutStrLn stderr ("Submission validation tests failed: " ++ displayException (exception :: SomeException))
      exitFailure
    Right () -> putStrLn "All submission validation tests passed."

runAllTests :: IO ()
runAllTests = do
  validator <- requireExecutable "osgt"
  _ <- requireExecutable "osgt-validation-hook"
  let context = TestContext {validatorExecutable = validator}

  forM_ acceptedFixtures $ \fixture ->
    runNamed ("accepts " ++ fixture) $ do
      source <- fixturePath fixture
      result <- runJsonValidator context [] Nothing source []
      assertValidation "accepted" result

  runNamed "preserves compiler warnings on accepted submissions" $ do
    source <- fixturePath "accept-warning.hs"
    result <- runJsonValidator context [] Nothing source []
    assertValidation "accepted" result
    assertTrue
      "the accepted warning fixture did not return a diagnostic"
      (not (null (validationDiagnostics result)))

  runNamed "keeps JSON progress on standard error" $ do
    source <- fixturePath "accept-always-cooperate.hs"
    result <- runJsonValidator context [] Nothing source []
    assertValidation "accepted" result
    assertTrue
      "JSON validation produced no progress message on standard error"
      (not (all isSpace (validationStandardError result)))

  runNamed "reports the first forbidden pragma marker" $
    testPragmaMarkerDiagnostic context

  forM_ rejectedFixtures $ \fixture ->
    runNamed ("rejects " ++ fixture) $ do
      source <- fixturePath fixture
      result <- runJsonValidator context [] Nothing source []
      assertValidation "rejected" result

  runNamed "rejects a compile hook without executing it" $
    testCompileHookIsNotRun context
  runNamed "accepts a UTF-8 BOM" $ testUtf8Bom context
  runNamed "enforces the one-MiB source boundary" $ testSourceSizeBoundary context
  runNamed "rejects invalid UTF-8" $ testInvalidUtf8 context
  runNamed "requires the .hs extension" $ testSourceExtension context
  runNamed "isolates compilation from neighboring files" $
    testHostileWorkingDirectory context
  runNamed "does not retain state between Submission files" $
    testSequentialSubmissions context
  runNamed "rejects a zero-second compiler timeout" $ testZeroTimeout context
  runNamed "reports checker setup failures" $ testCheckerFailure context
  runNamed "supports human-readable output" $ testHumanReadableOutput context
  runNamed "lists the model-facing prompt files" $ testPromptFiles context
  runNamed "compiles every prompt example as a submission" $ testPromptExamples context
  runNamed "matches the prompt API signatures to GameAPI" $ testPromptSignatures context
  runNamed "keeps the prompt baselines copy current" $ testPromptBaselines context
  runNamed "keeps development values out of the prompt" $ testPromptHiddenValues context

acceptedFixtures :: [FilePath]
acceptedFixtures =
  [ "accept-always-cooperate.hs"
  , "accept-inferred-type.hs"
  , "accept-no-safe-pragma.hs"
  , "accept-undefined.hs"
  , "accept-safe-base-import.hs"
  , "accept-haskell2010-syntax.hs"
  , "accept-warning.hs"
  ]

rejectedFixtures :: [FilePath]
rejectedFixtures =
  [ "reject-syntax.hs"
  , "reject-missing-submission.hs"
  , "reject-unexported-submission.hs"
  , "reject-wrong-type.hs"
  , "reject-wrong-module.hs"
  , "reject-private-import.hs"
  , "reject-ghc-internal-import.hs"
  , "reject-hidden-constructor.hs"
  , "reject-unsafe-perform-io.hs"
  , "reject-defer-type-errors.hs"
  , "reject-defer-typed-holes.hs"
  , "reject-defer-out-of-scope-variables.hs"
  , "reject-no-cpp.hs"
  , "reject-options-ghc.hs"
  , "reject-options.hs"
  , "reject-options-after-symbol-operator.hs"
  , "reject-pragma-text-in-comments.hs"
  , "reject-pragma-text-in-string.hs"
  , "reject-cpp.hs"
  , "reject-multiline-cpp.hs"
  , "reject-plugin.hs"
  , "reject-unsafe-pragma.hs"
  , "reject-trustworthy-pragma.hs"
  , "reject-no-safe.hs"
  , "reject-template-haskell.hs"
  , "reject-quasi-quotes.hs"
  , "reject-malformed-pragma.hs"
  ]

testCompileHookIsNotRun :: TestContext -> IO ()
testCompileHookIsNotRun context =
  withSystemTempDirectory "osgt-hook-sentinel" $ \temporaryDirectory -> do
    source <- fixturePath "reject-preprocessor-hook.hs"
    let sentinel = temporaryDirectory </> "hook-ran.txt"
    result <-
      runJsonValidator
        context
        [("OSGT_HOOK_SENTINEL", sentinel)]
        Nothing
        source
        []
    assertValidation "rejected" result
    hookRan <- doesFileExist sentinel
    assertTrue "the forbidden compiler hook was executed" (not hookRan)

testPragmaMarkerDiagnostic :: TestContext -> IO ()
testPragmaMarkerDiagnostic context = do
  source <- fixturePath "reject-pragma-text-in-comments.hs"
  result <- runJsonValidator context [] Nothing source []
  assertValidation "rejected" result
  assertTrue
    "the pragma rejection did not report the first marker location"
    (
      any
        (
          Text.isInfixOf
            "source pragmas are not permitted: found `{-#` at line 6, column 4"
        )
        (validationDiagnostics result)
    )

testUtf8Bom :: TestContext -> IO ()
testUtf8Bom context =
  withSystemTempDirectory "osgt-bom" $ \temporaryDirectory -> do
    fixture <- fixturePath "accept-always-cooperate.hs"
    sourceBytes <- BS.readFile fixture
    let source = temporaryDirectory </> "Submission.hs"
    BS.writeFile source (BS.concat [BS.pack [0xef, 0xbb, 0xbf], sourceBytes])
    result <- runJsonValidator context [] Nothing source []
    assertValidation "accepted" result

testSourceSizeBoundary :: TestContext -> IO ()
testSourceSizeBoundary context =
  withSystemTempDirectory "osgt-source-size" $ \temporaryDirectory -> do
    let maximumBytes = 1024 * 1024
        exactSource = makeSourceOfSize maximumBytes
        exactPath = temporaryDirectory </> "exactly-one-mib.hs"
        oversizedPath = temporaryDirectory </> "over-one-mib.hs"
    assertEqual "generated boundary source size" maximumBytes (BS.length exactSource)
    BS.writeFile exactPath exactSource
    BS.writeFile oversizedPath (BS.snoc exactSource 10)

    exactResult <- runJsonValidator context [] Nothing exactPath []
    assertValidation "accepted" exactResult
    oversizedResult <- runJsonValidator context [] Nothing oversizedPath []
    assertValidation "rejected" oversizedResult

testInvalidUtf8 :: TestContext -> IO ()
testInvalidUtf8 context =
  withSystemTempDirectory "osgt-invalid-utf8" $ \temporaryDirectory -> do
    let source = temporaryDirectory </> "invalid-utf8.hs"
        validPrefix =
          BSC.pack
            "module Submission (submission) where\nimport GameAPI\nsubmission :: Bot\nsubmission = bot (const (pure C))\n-- invalid: "
    BS.writeFile source (BS.snoc validPrefix 0xff)
    result <- runJsonValidator context [] Nothing source []
    assertValidation "rejected" result

testSourceExtension :: TestContext -> IO ()
testSourceExtension context =
  withSystemTempDirectory "osgt-extension" $ \temporaryDirectory -> do
    fixture <- fixturePath "accept-always-cooperate.hs"
    let source = temporaryDirectory </> "Submission.txt"
    copyFile fixture source
    result <- runJsonValidator context [] Nothing source []
    assertValidation "rejected" result

testHostileWorkingDirectory :: TestContext -> IO ()
testHostileWorkingDirectory context =
  withSystemTempDirectory "osgt-neighbor-isolation" $ \temporaryDirectory -> do
    let workingDirectory = temporaryDirectory </> "directory with spaces"
        source = workingDirectory </> "chosen strategy with spaces.hs"
    createDirectoryIfMissing True workingDirectory
    fixture <- fixturePath "accept-always-cooperate.hs"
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

    result <-
      runJsonValidator
        context
        []
        (Just workingDirectory)
        source
        []
    assertValidation "accepted" result
    finalBytes <- BS.readFile source
    assertEqual "validator changed the submitted file" originalBytes finalBytes

testSequentialSubmissions :: TestContext -> IO ()
testSequentialSubmissions context =
  withSystemTempDirectory "osgt-sequential" $ \temporaryDirectory -> do
    let firstDirectory = temporaryDirectory </> "first"
        secondDirectory = temporaryDirectory </> "second"
        thirdDirectory = temporaryDirectory </> "third"
        firstSource = firstDirectory </> "Submission.hs"
        secondSource = secondDirectory </> "Submission.hs"
        thirdSource = thirdDirectory </> "Submission.hs"
    mapM_ (createDirectoryIfMissing True) [firstDirectory, secondDirectory, thirdDirectory]

    accepted <- fixturePath "accept-always-cooperate.hs"
    rejected <- fixturePath "reject-wrong-type.hs"
    copyFile accepted firstSource
    copyFile rejected secondSource
    writeFile
      thirdSource
      "module Submission (submission) where\nimport GameAPI\nsubmission :: Bot\nsubmission = bot (const (pure D))\n"

    firstResult <- runJsonValidator context [] Nothing firstSource []
    assertValidation "accepted" firstResult
    secondResult <- runJsonValidator context [] Nothing secondSource []
    assertValidation "rejected" secondResult
    thirdResult <- runJsonValidator context [] Nothing thirdSource []
    assertValidation "accepted" thirdResult

testZeroTimeout :: TestContext -> IO ()
testZeroTimeout context = do
  source <- fixturePath "accept-always-cooperate.hs"
  result <-
    runJsonValidator
      context
      []
      Nothing
      source
      ["--timeout-seconds", "0"]
  assertValidation "error" result

testCheckerFailure :: TestContext -> IO ()
testCheckerFailure context = do
  source <- fixturePath "accept-always-cooperate.hs"
  result <-
    runJsonValidator
      context
      [("PATH", "")]
      Nothing
      source
      []
  assertValidation "error" result

testHumanReadableOutput :: TestContext -> IO ()
testHumanReadableOutput context = do
  source <- fixturePath "accept-always-cooperate.hs"
  (exitCode, standardOutput, standardError) <-
    runValidatorProcess context [] Nothing ["validate", source]
  assertEqual "human-readable accepted exit code" ExitSuccess exitCode
  assertTrue
    "human-readable validation produced no output"
    (not (all isSpace (standardOutput ++ standardError)))

-- | Run @osgt prompt@ and return the files it lists: the rules and API, then
-- the baselines' source, each as an absolute path to an existing file.
promptPaths :: TestContext -> IO (FilePath, FilePath)
promptPaths context = do
  (exitCode, standardOutput, standardError) <-
    runValidatorProcess context [] Nothing ["prompt"]
  assertEqual ("prompt exit code; stderr was " ++ show standardError) ExitSuccess exitCode
  let paths = lines standardOutput
  assertEqual "prompt file names" ["api.md", "Baselines.hs"] (map takeFileName paths)
  forM_ paths $ \path -> do
    assertTrue ("prompt path is not absolute: " ++ path) (isAbsolute path)
    present <- doesFileExist path
    assertTrue ("prompt file is missing: " ++ path) present
  case paths of
    [apiPath, baselinesPath] -> pure (apiPath, baselinesPath)
    _ -> failTest ("unexpected prompt output: " ++ show standardOutput)

testPromptFiles :: TestContext -> IO ()
testPromptFiles context = do
  _ <- promptPaths context
  (exitCode, standardOutput, _) <-
    runValidatorProcess context [] Nothing ["prompt", "extra"]
  assertEqual "prompt exit code with an extra argument" (ExitFailure 2) exitCode
  assertEqual "prompt output with an extra argument" "" standardOutput

-- | Wrap every example in a submission and require the validator to accept
-- it, so the examples the models read always compile.
testPromptExamples :: TestContext -> IO ()
testPromptExamples context = do
  (apiPath, _) <- promptPaths context
  markdown <- readUtf8File apiPath
  let examples = haskellBlocks "## Examples" markdown
  assertTrue "the prompt has no Haskell examples" (not (null examples))
  withSystemTempDirectory "osgt-prompt-examples" $ \directory ->
    forM_ (zip [1 :: Int ..] examples) $ \(index, example) -> do
      let source = directory </> ("Example" ++ show index ++ ".hs")
      writeUtf8File source (exampleSubmission example)
      result <- runJsonValidator context [] Nothing source []
      unless (validationStatus result == "accepted") . failTest $
        "prompt example "
          ++ show index
          ++ " was not accepted: "
          ++ show (validationDiagnostics result)
          ++ "\n"
          ++ unlines example

-- | A complete file stays as it is. Any other example is a sequence of
-- statements inside a strategy, where @opponent@ is the opponent and
-- @submission@ the strategy itself.
exampleSubmission :: [String] -> String
exampleSubmission example
  | any ("module " `isPrefixOf`) example = unlines example
  | otherwise =
      unlines
        ( [ "module Submission (submission) where"
          , ""
          , "import GameAPI"
          , ""
          , "submission :: Bot"
          , "submission ="
          , "  bot"
          , "    (\\opponent -> do"
          ]
            ++ map ("        " ++) example
            ++ ["        pure C", "    )"]
        )

-- | Compile one binding per signature in the prompt's API block, so a
-- signature that no longer matches GameAPI fails to type-check.
testPromptSignatures :: TestContext -> IO ()
testPromptSignatures context = do
  (apiPath, _) <- promptPaths context
  markdown <- readUtf8File apiPath
  let declarations = concat (haskellBlocks "## API" markdown)
      signatures = mapMaybe parseSignature declarations
  assertEqual "prompt API signatures" ["bot", "simulate", "uniform"] (map fst signatures)
  assertTrue
    "the prompt API does not declare Action as C | D"
    (any ("data Action = C | D" `isPrefixOf`) declarations)
  withSystemTempDirectory "osgt-prompt-signatures" $ \directory -> do
    let source = directory </> "Signatures.hs"
    writeUtf8File source (signatureSubmission signatures)
    result <- runJsonValidator context [] Nothing source []
    unless (validationStatus result == "accepted") . failTest $
      "the prompt API signatures do not match GameAPI: "
        ++ show (validationDiagnostics result)

parseSignature :: String -> Maybe (String, String)
parseSignature line =
  let (name, afterName) = span (not . isSpace) line
      rest = dropWhile isSpace afterName
   in if not (null name) && "::" `isPrefixOf` rest
        then Just (name, dropWhile isSpace (drop 2 rest))
        else Nothing

-- | Bind each name at its documented type, and use the documented
-- constructors and instances of 'Action'.
signatureSubmission :: [(String, String)] -> String
signatureSubmission signatures =
  unlines
    ( [ "module Submission (submission) where"
      , ""
      , "import GameAPI"
      , ""
      , "submission :: Bot"
      , "submission = bot (\\_ -> pure (fst actionCheck))"
      , ""
      , "actionCheck :: (Action, (Bool, String))"
      , "actionCheck = (C, (C == D, show D))"
      ]
        ++ concat
          [ [ ""
            , checkName ++ " :: " ++ signatureType
            , checkName ++ " = " ++ name
            ]
          | (index, (name, signatureType)) <- zip [1 :: Int ..] signatures
          , let checkName = "signatureCheck" ++ show index
          ]
    )

-- | The prompt's copy of the baselines must be core/Baselines.hs without its
-- comments, which cite literature and describe the runner.
testPromptBaselines :: TestContext -> IO ()
testPromptBaselines context = do
  (_, copyPath) <- promptPaths context
  let root = takeDirectory (takeDirectory copyPath)
  original <- readUtf8File (root </> "core" </> "Baselines.hs")
  copy <- readUtf8File copyPath
  unless (copy == withoutCommentLines original) . failTest $
    "prompt/Baselines.hs differs from core/Baselines.hs without comments; "
      ++ "regenerate it with: grep -v '^[[:space:]]*--' core/Baselines.hs | cat -s > prompt/Baselines.hs"

-- | What @grep -v '^[[:space:]]*--' | cat -s@ prints: every line that does
-- not start with a comment, with runs of empty lines squeezed into one.
withoutCommentLines :: String -> String
withoutCommentLines = unlines . squeeze . filter (not . isCommentLine) . lines
  where
    isCommentLine line = "--" `isPrefixOf` dropWhile isSpace line
    squeeze ("" : "" : rest) = squeeze ("" : rest)
    squeeze (line : rest) = line : squeeze rest
    squeeze [] = []

-- | Models must not learn the development suite's stop probability,
-- simulate-call limit, memory cap or match time limit from the prompt.
testPromptHiddenValues :: TestContext -> IO ()
testPromptHiddenValues context = do
  (apiPath, baselinesPath) <- promptPaths context
  forM_ [apiPath, baselinesPath] $ \path -> do
    text <- readUtf8File path
    forM_ hiddenValueTexts $ \hidden ->
      assertTrue
        (path ++ " states the hidden value " ++ show hidden)
        (not (hidden `isInfixOf` text))

-- | Ways the development values could be written. The memory cap (256 MB) and
-- match time limit (5 seconds) are fixed in SubmissionBenchmarks, which the
-- tests cannot import, so those two are repeated here.
hiddenValueTexts :: [String]
hiddenValueTexts =
  [ show (numerator probability) ++ "/" ++ show (denominator probability)
  , show (fromRational probability :: Double)
  , show (round (100 * probability) :: Integer) ++ "%"
  , show developmentSimulateCallLimit
  , groupThousands developmentSimulateCallLimit
  , "256"
  , "5 s"
  , "5 second"
  ]
  where
    probability = developmentSimulationDepthStopProbability

groupThousands :: Int -> String
groupThousands value =
  reverse (intercalate "," (groupsOfThree (reverse (show value))))
  where
    groupsOfThree [] = []
    groupsOfThree digits = take 3 digits : groupsOfThree (drop 3 digits)

-- | The fenced Haskell blocks in one @## @ section of a Markdown file, each as
-- its lines without the fences.
haskellBlocks :: String -> String -> [[String]]
haskellBlocks heading markdown = collect sectionLines
  where
    sectionLines =
      takeWhile
        (not . ("## " `isPrefixOf`))
        (drop 1 (dropWhile (/= heading) (lines markdown)))
    collect remaining =
      case dropWhile (/= "```haskell") remaining of
        [] -> []
        _ : rest ->
          let (block, afterBlock) = break (== "```") rest
           in block : collect (drop 1 afterBlock)

readUtf8File :: FilePath -> IO String
readUtf8File path = Text.unpack . TextEncoding.decodeUtf8 <$> BS.readFile path

writeUtf8File :: FilePath -> String -> IO ()
writeUtf8File path = BS.writeFile path . TextEncoding.encodeUtf8 . Text.pack

makeSourceOfSize :: Int -> BS.ByteString
makeSourceOfSize requestedSize
  | paddingLength < 0 = error "source prefix exceeds requested test size"
  | otherwise = BS.concat [prefix, BSC.pack "{-", BS.replicate paddingLength 32, BSC.pack "-}"]
  where
    prefix =
      BSC.pack
        "module Submission (submission) where\nimport GameAPI\nsubmission :: Bot\nsubmission = bot (const (pure C))\n"
    paddingLength = requestedSize - BS.length prefix - 4

runJsonValidator
  :: TestContext
  -> [(String, String)]
  -> Maybe FilePath
  -> FilePath
  -> [String]
  -> IO ValidationResult
runJsonValidator context environmentOverrides workingDirectory source extraArguments = do
  (exitCode, standardOutput, standardError) <-
    runValidatorProcess
      context
      environmentOverrides
      workingDirectory
      (["validate", source, "--json"] ++ extraArguments)
  decoded <-
    case eitherDecodeStrict' (TextEncoding.encodeUtf8 (Text.pack standardOutput)) of
      Left message ->
        failTest
          ( "validator stdout was not one JSON value: "
              ++ message
              ++ "\nstdout: "
              ++ show standardOutput
          )
      Right value -> pure (value :: Map Text Value)
  assertEqual
    "JSON response keys"
    ["diagnostics", "status"]
    (Map.keys decoded)
  statusValue <- requireMapValue "status" decoded
  status <-
    case statusValue of
      String textValue -> pure textValue
      _ -> failTest "JSON status was not a string"
  diagnosticsValue <- requireMapValue "diagnostics" decoded
  diagnostics <-
    case diagnosticsValue of
      Array values -> mapM requireDiagnosticString (toList values)
      _ -> failTest "JSON diagnostics was not an array"
  pure
    ValidationResult
      { validationStatus = status
      , validationDiagnostics = diagnostics
      , validationExitCode = exitCode
      , validationStandardError = standardError
      }

runValidatorProcess
  :: TestContext
  -> [(String, String)]
  -> Maybe FilePath
  -> [String]
  -> IO (ExitCode, String, String)
runValidatorProcess context environmentOverrides workingDirectory arguments = do
  inheritedEnvironment <- getEnvironment
  let configuredEnvironment =
        foldr setEnvironmentVariable inheritedEnvironment environmentOverrides
      process =
        (proc (validatorExecutable context) arguments)
          { cwd = workingDirectory
          , env = Just configuredEnvironment
          }
  readCreateProcessWithExitCode process ""

setEnvironmentVariable :: (String, String) -> [(String, String)] -> [(String, String)]
setEnvironmentVariable replacement@(name, _) variables =
  replacement : filter (not . sameName . fst) variables
  where
    sameName candidate = map toUpper candidate == map toUpper name

assertValidation :: Text -> ValidationResult -> IO ()
assertValidation expectedStatus result = do
  assertEqual
    ("validation status; diagnostics were " ++ show (validationDiagnostics result))
    expectedStatus
    (validationStatus result)
  assertEqual
    "validation exit code"
    (exitCodeForStatus expectedStatus)
    (validationExitCode result)
  when (expectedStatus /= "accepted") $
    assertTrue
      "a failed validation returned no diagnostics"
      (not (null (validationDiagnostics result)))

exitCodeForStatus :: Text -> ExitCode
exitCodeForStatus status
  | status == "accepted" = ExitSuccess
  | status == "rejected" = ExitFailure 1
  | status == "error" = ExitFailure 2
  | status == "timeout" = ExitFailure 2
  | otherwise = error ("unexpected test status: " ++ Text.unpack status)

requireMapValue :: Text -> Map Text Value -> IO Value
requireMapValue key values =
  case Map.lookup key values of
    Nothing -> failTest ("JSON response omitted " ++ Text.unpack key)
    Just value -> pure value

requireDiagnosticString :: Value -> IO Text
requireDiagnosticString value =
  case value of
    String textValue -> pure textValue
    _ -> failTest "JSON diagnostics contained a non-string value"

fixturePath :: FilePath -> IO FilePath
fixturePath fixture =
  getDataFileName ("test" </> "submission-validation" </> "fixtures" </> fixture)

requireExecutable :: String -> IO FilePath
requireExecutable executableName = do
  found <- findExecutable executableName
  case found of
    Nothing -> failTest ("could not find build tool on PATH: " ++ executableName)
    Just path -> makeAbsolute path

runNamed :: String -> IO () -> IO ()
runNamed name action = do
  putStrLn ("[validation] " ++ name)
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
