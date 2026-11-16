-- | The entry point of the tournament's child process. The tournament command
-- generates a runner whose main function passes every compiled submission, in
-- configuration order, to 'runTournamentChild'. Each child process performs
-- exactly one final bot run, so a crash or timeout belongs to one run, and the
-- other run of the same match still produces its action.
module TournamentChild (runTournamentChild) where

import Control.Exception
  ( IOException
  , SomeException
  , displayException
  , evaluate
  , try
  )
import Data.Char (isControl)
import Game (Action (C, D))
import Match (BotSeed, runFinalBot)
import Strategy (Bot)
import System.IO (hFlush, hSetEncoding, stdout, utf8)
import Text.Read (readMaybe)
import TournamentSeeds (parseBotSeedHex)

data RunRequest = RunRequest
  { requestActingBot :: !Int
  , requestOpponentBot :: !Int
  , requestSampledDepth :: !Integer
  , requestBotSeed :: !BotSeed
  }

-- | Read one request line from standard input and print exactly one response
-- line to standard output.
--
-- Request: @OSGT_RUN_REQUEST_V1 ACTING OPPONENT DEPTH BOT-SEED@, where ACTING
-- and OPPONENT are zero-based positions in the participant list, DEPTH is the
-- match's sampled simulation depth, and BOT-SEED is the acting position's
-- derived seed as 64 hexadecimal characters. The parent derives DEPTH and
-- BOT-SEED from the secret master seeds, so this process never holds a master
-- seed. Using standard input keeps the bot seed out of the process's argument list
-- (which can be read by other programs).
--
-- Response: @OSGT_RUN_V1 ok C@ or @OSGT_RUN_V1 ok D@ for a returned action;
-- @OSGT_RUN_V1 error MESSAGE@ when bot code threw an exception; and
-- @OSGT_RUN_V1 bad_request MESSAGE@ when the request itself was invalid, which
-- the parent treats as a failure of the tournament, not of a bot.
runTournamentChild :: [Bot] -> IO ()
runTournamentChild participants = do
  hSetEncoding stdout utf8
  requestLine <- try getLine
  response <-
    case requestLine of
      Left exception ->
        pure
          ( badRequest
              ("could not read the request: " ++ show (exception :: IOException))
          )
      Right line ->
        case parseRequest (length participants) line of
          Left message -> pure (badRequest message)
          Right request -> performRun participants request
  putStrLn response
  hFlush stdout

parseRequest :: Int -> String -> Either String RunRequest
parseRequest participantCount line =
  case words line of
    ["OSGT_RUN_REQUEST_V1", actingText, opponentText, depthText, seedText] -> do
      acting <- parseIndex "acting bot" actingText
      opponent <- parseIndex "opponent" opponentText
      depth <-
        case readMaybe depthText of
          Just value | value >= 0 -> Right value
          _ -> Left "invalid simulation depth"
      seed <- parseBotSeedHex seedText
      pure
        RunRequest
          { requestActingBot = acting
          , requestOpponentBot = opponent
          , requestSampledDepth = depth
          , requestBotSeed = seed
          }
    _ -> Left "malformed request"
  where
    parseIndex label text =
      case readMaybe text of
        Just index | index >= 0 && index < participantCount -> Right index
        _ -> Left ("invalid " ++ label ++ " position")

-- | Run the requested bot and describe the outcome. Any exception raised while
-- the bot chooses its action, including one raised by a bot it simulates,
-- becomes an @error@ response, so the parent can tell a failed bot run from a
-- broken runner.
performRun :: [Bot] -> RunRequest -> IO String
performRun participants request = do
  outcome <-
    try
      ( runFinalBot
          (requestSampledDepth request)
          (requestBotSeed request)
          (participants !! requestActingBot request)
          (participants !! requestOpponentBot request)
      )
  case outcome of
    Right action -> pure ("OSGT_RUN_V1 ok " ++ actionCode action)
    Left exception -> do
      message <- describeException exception
      pure ("OSGT_RUN_V1 error " ++ message)

-- | Turn an exception into one line of at most 'messageCharacterLimit'
-- characters. Submitted code chose the exception, so producing its text may
-- itself throw; the run is then still reported as an error.
describeException :: SomeException -> IO String
describeException exception = do
  rendered <-
    try
      ( evaluate
          ( forceCharacters
              ( map replaceControl
                  (take messageCharacterLimit (displayException exception))
              )
          )
      )
  pure (either unavailable id rendered)
  where
    unavailable :: SomeException -> String
    unavailable _ = "the exception message could not be displayed"

forceCharacters :: String -> String
forceCharacters text = foldr seq () text `seq` text

-- A response must stay on one line, so control characters such as newlines
-- become spaces.
replaceControl :: Char -> Char
replaceControl character
  | isControl character = ' '
  | otherwise = character

messageCharacterLimit :: Int
messageCharacterLimit = 500

badRequest :: String -> String
badRequest message = "OSGT_RUN_V1 bad_request " ++ message

actionCode :: Action -> String
actionCode C = "C"
actionCode D = "D"
