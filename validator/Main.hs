module Main (main) where

import Control.Exception (SomeException, displayException, try)
import Control.Monad (filterM)
import qualified Data.ByteString.Lazy.Char8 as LBS8
import Data.Char (ord)
import Numeric (showHex)
import SubmissionBenchmarks
  ( benchmarkExitCode
  , encodeBaselineReport
  , infrastructureErrorReport
  , runBaselines
  )
import SubmissionMatch
  ( encodeMatchReport
  , matchErrorReport
  , matchExitCode
  , runHeadToHead
  )
import SubmissionTournament
  ( encodeTournamentReport
  , runTournament
  , tournamentErrorReport
  , tournamentExitCode
  )
import SubmissionValidation
  ( ValidationResult (..)
  , ValidationStatus (..)
  , findProjectRoot
  , validateSubmission
  )
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.Exit (ExitCode (..), exitWith)
import System.FilePath ((</>))
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

data OutputMode
  = HumanOutput
  | JsonOutput
  deriving (Eq, Show)

data Command = ValidateCommand
  { commandPath :: FilePath
  , commandOutputMode :: OutputMode
  , commandTimeoutSeconds :: Int
  }

defaultTimeoutSeconds :: Int
defaultTimeoutSeconds = 30

main :: IO ()
main = do
  arguments <- getArgs
  case arguments of
    "baselines" : baselineArguments -> runBaselinesCommand baselineArguments
    "match" : matchArguments -> runMatchCommand matchArguments
    "tournament" : tournamentArguments -> runTournamentCommand tournamentArguments
    "prompt" : promptArguments -> runPromptCommand promptArguments
    _ -> runValidationCommand arguments

runValidationCommand :: [String] -> IO ()
runValidationCommand arguments =
  case parseCommand arguments of
    Left message -> do
      let mode = if "--json" `elem` arguments then JsonOutput else HumanOutput
      emitResult mode (ValidationResult ValidationError [message, usage])
      exitWith (ExitFailure 2)
    Right command -> do
      outcome <- try (runCommand command)
      result <-
        case outcome of
          Left exception ->
            pure
              ( ValidationResult
                  ValidationError
                  ["validation checker failed: " ++ displayException (exception :: SomeException)]
              )
          Right validationResult -> pure validationResult
      emitResult (commandOutputMode command) result
      exitWith (statusExitCode (validationStatus result))

runBaselinesCommand :: [String] -> IO ()
runBaselinesCommand arguments = do
  report <-
    case parseBaselinesArguments arguments of
      Left message ->
        pure
          (infrastructureErrorReport (message ++ "; " ++ baselinesUsage))
      Right (path, includeMatches) -> do
        outcome <- try (runBaselines includeMatches path)
        case outcome of
          Left exception ->
            pure
              ( infrastructureErrorReport
                  ( "baseline evaluation failed: "
                      ++ displayException (exception :: SomeException)
                  )
              )
          Right result -> pure result
  LBS8.putStrLn (encodeBaselineReport report)
  exitWith (benchmarkExitCode report)

parseBaselinesArguments :: [String] -> Either String (FilePath, Bool)
parseBaselinesArguments [path] = Right (path, False)
parseBaselinesArguments [path, "--include-matches"] = Right (path, True)
parseBaselinesArguments [_path, option] = Left ("unknown option: " ++ option)
parseBaselinesArguments _ = Left "expected one submission path"

baselinesUsage :: String
baselinesUsage = "usage: osgt baselines PATH [--include-matches]"

-- | Always print exactly one JSON report, as the baselines command does.
runMatchCommand :: [String] -> IO ()
runMatchCommand arguments = do
  report <-
    case parseMatchArguments arguments of
      Left message ->
        pure (matchErrorReport "arguments" [message ++ "; " ++ matchUsage])
      Right (submissionPath, opponentPath, includeMatches) -> do
        outcome <- try (runHeadToHead includeMatches submissionPath opponentPath)
        case outcome of
          Left exception ->
            pure
              ( matchErrorReport
                  "infrastructure"
                  [ "match failed: "
                      ++ displayException (exception :: SomeException)
                  ]
              )
          Right result -> pure result
  LBS8.putStrLn (encodeMatchReport report)
  exitWith (matchExitCode report)

parseMatchArguments :: [String] -> Either String (FilePath, FilePath, Bool)
parseMatchArguments [submissionPath, opponentPath] =
  Right (submissionPath, opponentPath, False)
parseMatchArguments [submissionPath, opponentPath, "--include-matches"] =
  Right (submissionPath, opponentPath, True)
parseMatchArguments [_submissionPath, _opponentPath, option] =
  Left ("unknown option: " ++ option)
parseMatchArguments _ = Left "expected a submission path and an opponent path"

matchUsage :: String
matchUsage = "usage: osgt match SUBMISSION OPPONENT [--include-matches]"

-- | Always print exactly one JSON report, as the baselines command does.
runTournamentCommand :: [String] -> IO ()
runTournamentCommand arguments = do
  report <-
    case parseTournamentArguments arguments of
      Left message ->
        pure (tournamentErrorReport "arguments" [message ++ "; " ++ tournamentUsage])
      Right (configPath, seedsPath, outputDirectory) -> do
        outcome <- try (runTournament configPath seedsPath outputDirectory)
        case outcome of
          Left exception ->
            pure
              ( tournamentErrorReport
                  "infrastructure"
                  [ "tournament failed: "
                      ++ displayException (exception :: SomeException)
                  ]
              )
          Right result -> pure result
  LBS8.putStrLn (encodeTournamentReport report)
  exitWith (tournamentExitCode report)

-- | Accept the configuration path followed by both required options, in
-- either order.
parseTournamentArguments :: [String] -> Either String (FilePath, FilePath, FilePath)
parseTournamentArguments (configPath : options)
  | take 1 configPath == "-" = Left "expected the configuration path first"
  | otherwise = collect Nothing Nothing options
  where
    collect (Just seedsPath) (Just outputDirectory) [] =
      Right (configPath, seedsPath, outputDirectory)
    collect Nothing outputDirectory ("--seeds-file" : value : rest) =
      collect (Just value) outputDirectory rest
    collect seedsPath Nothing ("--output-dir" : value : rest) =
      collect seedsPath (Just value) rest
    collect _ _ [] = Left "both --seeds-file and --output-dir are required"
    collect _ _ (option : _) = Left ("unexpected or repeated argument: " ++ option)
parseTournamentArguments [] = Left "expected a tournament configuration path"

tournamentUsage :: String
tournamentUsage =
  "usage: osgt tournament CONFIG --seeds-file PATH --output-dir DIRECTORY"

-- | The files that describe the game to the models writing strategies,
-- relative to the repository root and in the order they belong in a prompt.
-- They are the only part of this repository meant for those models.
promptFiles :: [FilePath]
promptFiles = ["prompt" </> "api.md", "prompt" </> "Baselines.hs"]

-- | Print the absolute path of every model-facing file, one per line, so the
-- generation loop can append the files to its prompt. The files come from
-- this checker's own repository, never from the caller's directory.
runPromptCommand :: [String] -> IO ()
runPromptCommand [] = do
  outcome <- try promptFilePaths
  case outcome of
    Left exception -> do
      hPutStrLn stderr ("osgt prompt failed: " ++ displayException (exception :: SomeException))
      exitWith (ExitFailure 2)
    Right paths -> mapM_ putStrLn paths
runPromptCommand _ = do
  hPutStrLn stderr promptUsage
  exitWith (ExitFailure 2)

promptFilePaths :: IO [FilePath]
promptFilePaths = do
  root <- findProjectRoot
  let paths = map (root </>) promptFiles
  missing <- filterM (fmap not . doesFileExist) paths
  case missing of
    [] -> pure paths
    _ -> ioError (userError ("missing prompt files: " ++ unwords missing))

promptUsage :: String
promptUsage = "usage: osgt prompt"

runCommand :: Command -> IO ValidationResult
runCommand command = do
  hPutStrLn stderr ("Validating " ++ commandPath command)
  validateSubmission (commandTimeoutSeconds command) (commandPath command)

parseCommand :: [String] -> Either String Command
parseCommand ("validate" : path : options) = do
  (mode, timeoutSeconds) <- parseOptions HumanOutput defaultTimeoutSeconds options
  pure
    ValidateCommand
      { commandPath = path
      , commandOutputMode = mode
      , commandTimeoutSeconds = timeoutSeconds
      }
parseCommand _ = Left "expected the validate command and one submission path"

parseOptions :: OutputMode -> Int -> [String] -> Either String (OutputMode, Int)
parseOptions mode timeoutSeconds [] = Right (mode, timeoutSeconds)
parseOptions HumanOutput timeoutSeconds ("--json" : rest) =
  parseOptions JsonOutput timeoutSeconds rest
parseOptions JsonOutput _ ("--json" : _) = Left "--json may be specified only once"
parseOptions mode _ ("--timeout-seconds" : value : rest) =
  case readMaybe value :: Maybe Int of
    Just seconds
      | seconds > 0
          && seconds <= maxBound `div` 1000000 ->
          parseOptions mode seconds rest
    _ -> Left "--timeout-seconds requires a positive whole number"
parseOptions _ _ ["--timeout-seconds"] =
  Left "--timeout-seconds requires a value"
parseOptions _ _ (option : _) = Left ("unknown option: " ++ option)

usage :: String
usage = "usage: osgt validate PATH [--json] [--timeout-seconds N]"

emitResult :: OutputMode -> ValidationResult -> IO ()
emitResult HumanOutput result = do
  putStrLn (statusName (validationStatus result))
  mapM_ putStrLn (validationDiagnostics result)
emitResult JsonOutput result =
  putStrLn
    ( "{\"status\":\""
        ++ statusName (validationStatus result)
        ++ "\",\"diagnostics\":["
        ++ commaSeparated (map jsonString (validationDiagnostics result))
        ++ "]}"
    )

statusName :: ValidationStatus -> String
statusName ValidationAccepted = "accepted"
statusName ValidationRejected = "rejected"
statusName ValidationError = "error"
statusName ValidationTimeout = "timeout"

statusExitCode :: ValidationStatus -> ExitCode
statusExitCode ValidationAccepted = ExitSuccess
statusExitCode ValidationRejected = ExitFailure 1
statusExitCode ValidationError = ExitFailure 2
statusExitCode ValidationTimeout = ExitFailure 2

commaSeparated :: [String] -> String
commaSeparated [] = ""
commaSeparated [value] = value
commaSeparated (value : rest) = value ++ "," ++ commaSeparated rest

jsonString :: String -> String
jsonString value = '"' : concatMap escapeJsonCharacter value ++ "\""

escapeJsonCharacter :: Char -> String
escapeJsonCharacter '"' = "\\\""
escapeJsonCharacter '\\' = "\\\\"
escapeJsonCharacter '\b' = "\\b"
escapeJsonCharacter '\f' = "\\f"
escapeJsonCharacter '\n' = "\\n"
escapeJsonCharacter '\r' = "\\r"
escapeJsonCharacter '\t' = "\\t"
escapeJsonCharacter character
  | codePoint < 0x20 = unicodeEscape codePoint
  | codePoint <= 0x7e = [character]
  | codePoint <= 0xffff = unicodeEscape codePoint
  | otherwise =
      let offset = codePoint - 0x10000
          highSurrogate = 0xd800 + offset `div` 0x400
          lowSurrogate = 0xdc00 + offset `mod` 0x400
       in unicodeEscape highSurrogate ++ unicodeEscape lowSurrogate
  where
    codePoint = ord character

unicodeEscape :: Int -> String
unicodeEscape codePoint =
  let hexadecimal = showHex codePoint ""
   in "\\u" ++ replicate (4 - length hexadecimal) '0' ++ hexadecimal
