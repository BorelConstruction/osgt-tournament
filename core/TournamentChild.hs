-- | The entry point of the tournament's child process. The tournament command
-- generates a runner whose main function passes every compiled submission, in
-- configuration order, to 'runTournamentChild'. Each child process performs
-- exactly one final bot run, so a crash or timeout belongs to one run, and the
-- other run of the same match still produces its action.
module TournamentChild
  ( runTournamentChild
  , renderRunRequest
  ) where

import Control.Exception
  ( AsyncException (HeapOverflow, StackOverflow)
  , IOException
  , SomeException
  , displayException
  , evaluate
  , fromException
  , try
  )
import Data.Char (isControl)
import Data.Ratio (denominator, numerator, (%))
import Game (Action (C, D))
import Match
  ( FinalRunResult (..)
  , FinalRunSetup (..)
  , SimulateCallLimitExceeded (..)
  , runFinalBot
  )
import Strategy (Bot)
import System.IO (hFlush, hSetEncoding, stdout, utf8)
import Text.Read (readMaybe)
import TournamentSeeds
  ( parseBotSeedHex
  , parseStopSeedHex
  , renderBotSeedHex
  , renderStopSeedHex
  )

data RunRequest = RunRequest
  { requestActingBot :: !Int
  , requestOpponentBot :: !Int
  , requestSetup :: !FinalRunSetup
  }

-- | Read one request line from standard input and print exactly one response
-- line to standard output.
--
-- Request: @OSGT_RUN_REQUEST_V3 ACTING OPPONENT STOP-NUMERATOR
-- STOP-DENOMINATOR CALL-LIMIT STOP-SEED BOT-SEED@ on one line, as
-- 'renderRunRequest' writes it. ACTING and OPPONENT are zero-based positions
-- in the participant list. STOP-NUMERATOR and STOP-DENOMINATOR give the
-- probability that each simulate call stops, and CALL-LIMIT is the most
-- simulate calls the run may make. STOP-SEED and BOT-SEED are the acting
-- position's derived seeds, as 64 hexadecimal characters each. The parent
-- derives both seeds from the secret master seeds, so this process never
-- holds a master seed. Using standard input keeps the seeds out of the
-- process's argument list (which can be read by other programs).
--
-- Response: @OSGT_RUN_V3 ok C CALLS@ or @OSGT_RUN_V3 ok D CALLS@ for a
-- returned action, where CALLS is the run's number of simulate calls;
-- @OSGT_RUN_V3 simulation_limit CALLS@ when the run went over its
-- simulate-call limit, where CALLS includes the call that ended it;
-- @OSGT_RUN_V3 memory_limit@ when the run's heap went over the cap set when
-- the runner was linked, or its stack overflowed;
-- @OSGT_RUN_V3 error MESSAGE@ when bot code threw an exception; and
-- @OSGT_RUN_V3 bad_request MESSAGE@ when the request itself was invalid, which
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

-- | Write the request for one final bot run, without the line ending. The
-- result contains the run's secret seeds; send it only to the child process.
renderRunRequest :: Int -> Int -> FinalRunSetup -> String
renderRunRequest acting opponent setup =
  unwords
    [ requestTag
    , show acting
    , show opponent
    , show (numerator (setupStopProbability setup))
    , show (denominator (setupStopProbability setup))
    , show (setupSimulateCallLimit setup)
    , renderStopSeedHex (setupStopSeed setup)
    , renderBotSeedHex (setupBotSeed setup)
    ]

requestTag :: String
requestTag = "OSGT_RUN_REQUEST_V3"

parseRequest :: Int -> String -> Either String RunRequest
parseRequest participantCount line =
  case words line of
    [tag, actingText, opponentText, numeratorText, denominatorText, limitText, stopSeedText, botSeedText]
      | tag == requestTag -> do
          acting <- parseIndex "acting bot" actingText
          opponent <- parseIndex "opponent" opponentText
          probability <- parseStopProbability numeratorText denominatorText
          callLimit <-
            case readMaybe limitText of
              Just limit | limit >= 1 -> Right limit
              _ -> Left "invalid simulate-call limit"
          stopSeed <- parseStopSeedHex stopSeedText
          botSeed <- parseBotSeedHex botSeedText
          pure
            RunRequest
              { requestActingBot = acting
              , requestOpponentBot = opponent
              , requestSetup =
                  FinalRunSetup
                    { setupStopProbability = probability
                    , setupSimulateCallLimit = callLimit
                    , setupStopSeed = stopSeed
                    , setupBotSeed = botSeed
                    }
              }
    _ -> Left "malformed request"
  where
    parseIndex label text =
      case readMaybe text of
        Just index | index >= 0 && index < participantCount -> Right index
        _ -> Left ("invalid " ++ label ++ " position")
    parseStopProbability numeratorText denominatorText =
      case (readMaybe numeratorText, readMaybe denominatorText) of
        (Just top, Just bottom)
          | top > 0 && top <= (bottom :: Integer) -> Right (top % bottom)
        _ -> Left "invalid stop probability"

-- | Run the requested bot and describe the outcome. A run that goes over its
-- simulate-call limit or its memory limit gets its own response. Any other
-- exception raised while the bot chooses its action, including one raised by
-- a bot it simulates, becomes an @error@ response, so the parent can tell a
-- failed bot run from a broken runner.
performRun :: [Bot] -> RunRequest -> IO String
performRun participants request = do
  outcome <-
    try
      ( runFinalBot
          (requestSetup request)
          (participants !! requestActingBot request)
          (participants !! requestOpponentBot request)
      )
  case outcome of
    Right result ->
      pure
        ( unwords
            [ responseTag ++ " ok"
            , actionCode (finalRunAction result)
            , show (finalRunSimulateCalls result)
            ]
        )
    Left exception
      | Just (SimulateCallLimitExceeded calls) <- fromException exception ->
          pure (responseTag ++ " simulation_limit " ++ show calls)
      | isMemoryExhaustion exception ->
          pure (responseTag ++ " memory_limit")
      | otherwise -> do
          message <- describeException exception
          pure (responseTag ++ " error " ++ message)

-- | GHC's runtime throws 'HeapOverflow' to the main thread when the heap goes
-- over the cap set when the runner was linked. A stack overflow also counts as
-- running out of memory.
isMemoryExhaustion :: SomeException -> Bool
isMemoryExhaustion exception =
  case fromException exception of
    Just HeapOverflow -> True
    Just StackOverflow -> True
    _ -> False

responseTag :: String
responseTag = "OSGT_RUN_V3"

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
badRequest message = responseTag ++ " bad_request " ++ message

actionCode :: Action -> String
actionCode C = "C"
actionCode D = "D"
