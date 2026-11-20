module Main (main) where

import Baselines (Baseline (..), baselineNameText, baselines)
import Control.Exception
  ( AsyncException (HeapOverflow, StackOverflow)
  , SomeException
  , fromException
  , throwIO
  , try
  )
import Data.List (find)
import Data.Word (Word64)
import DevelopmentSuite
  ( developmentSeeds
  , developmentSimulateCallLimit
  , developmentSimulationDepthStopProbability
  )
import Game (payoff)
import Match
  ( BotPosition (BotA, BotB)
  , FinalRunResult (..)
  , MatchConfig (..)
  , MatchId (..)
  , SimulateCallLimitExceeded (..)
  , finalRunSetup
  , runFinalBot
  )
import qualified Submission
import System.Environment (getArgs)
import Text.Read (readMaybe)

-- | How one final bot run ended.
data RunEnd
  = Finished FinalRunResult
  | OverLimit Limit

data Limit
  = SimulateCallLimit
  | MemoryLimit

-- This module is copied into the isolated build directory after Submission.hs
-- is removed. Keep its output protocol synchronized with parseChildResult.
--
-- It performs the match's two final bot runs one after the other, as
-- 'Match.runMatch' does, but separately, so that it can report which run went
-- over the simulate-call limit or the memory limit. Any other exception ends
-- the process with a nonzero exit code.
main :: IO ()
main = do
  arguments <- getArgs
  case arguments of
    [baselineText, identifierText] -> do
      baseline <- requireBaseline baselineText
      identifier <- requireMatchId identifierText
      let config =
            MatchConfig
              { matchId = MatchId identifier
              , matchSimulationDepthStopProbability =
                  developmentSimulationDepthStopProbability
              , matchSimulateCallLimit = developmentSimulateCallLimit
              }
          finalRun position actingBot opponentBot = do
            outcome <-
              try (runFinalBot (finalRunSetup developmentSeeds config position) actingBot opponentBot)
            either classifyException (pure . Finished) outcome
      submissionRun <- finalRun BotA Submission.submission (baselineBot baseline)
      line <- case submissionRun of
        OverLimit limit -> pure (limitLine limit "submission")
        Finished submissionResult -> do
          baselineRun <- finalRun BotB (baselineBot baseline) Submission.submission
          pure $ case baselineRun of
            OverLimit limit -> limitLine limit "baseline"
            Finished baselineResult -> resultLine submissionResult baselineResult
      putStrLn line
    _ -> ioError (userError "invalid runner arguments")

-- | A run that went over a limit gets its own outcome. Any other exception
-- propagates and ends the process with a nonzero exit code. The heap cap is
-- set when the runner is linked; a stack overflow also counts as running out
-- of memory.
classifyException :: SomeException -> IO RunEnd
classifyException exception
  | Just (SimulateCallLimitExceeded _) <- fromException exception =
      pure (OverLimit SimulateCallLimit)
  | Just HeapOverflow <- fromException exception = pure (OverLimit MemoryLimit)
  | Just StackOverflow <- fromException exception = pure (OverLimit MemoryLimit)
  | otherwise = throwIO exception

requireBaseline :: String -> IO Baseline
requireBaseline label =
  case find ((== label) . baselineNameText . baselineName) baselines of
    Just baseline -> pure baseline
    Nothing -> ioError (userError "unknown baseline")

requireMatchId :: String -> IO Word64
requireMatchId encoded =
  case readMaybe encoded of
    Just identifier -> pure identifier
    Nothing -> ioError (userError "invalid match ID")

-- | @OSGT_MATCH_V4 ok ACTION-A ACTION-B PAYOFF-A PAYOFF-B CALLS-A CALLS-B@,
-- where A is the submission and B the baseline.
resultLine :: FinalRunResult -> FinalRunResult -> String
resultLine resultA resultB =
  unwords
    [ "OSGT_MATCH_V4 ok"
    , show (finalRunAction resultA)
    , show (finalRunAction resultB)
    , show payoffA
    , show payoffB
    , show (finalRunSimulateCalls resultA)
    , show (finalRunSimulateCalls resultB)
    ]
  where
    (payoffA, payoffB) = payoff (finalRunAction resultA) (finalRunAction resultB)

-- | @OSGT_MATCH_V4 simulation_limit RUN@ or @OSGT_MATCH_V4 memory_limit RUN@,
-- where RUN is @submission@ or @baseline@: the final bot run that went over
-- the limit.
limitLine :: Limit -> String -> String
limitLine SimulateCallLimit run = "OSGT_MATCH_V4 simulation_limit " ++ run
limitLine MemoryLimit run = "OSGT_MATCH_V4 memory_limit " ++ run
