module Main (main) where

import Baselines (Baseline (..), baselineNameText, baselines)
import Control.Exception (try)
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
  , SimulateCallLimitExceeded
  , finalRunSetup
  , runFinalBot
  )
import qualified Submission
import System.Environment (getArgs)
import Text.Read (readMaybe)

-- This module is copied into the isolated build directory after Submission.hs
-- is removed. Keep its output protocol synchronized with parseChildResult.
--
-- It performs the match's two final bot runs one after the other, as
-- 'Match.runMatch' does, but separately, so that it can report which run went
-- over the simulate-call limit. Any other exception ends the process with a
-- nonzero exit code.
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
          finalRun position actingBot opponentBot =
            try (runFinalBot (finalRunSetup developmentSeeds config position) actingBot opponentBot)
              :: IO (Either SimulateCallLimitExceeded FinalRunResult)
      submissionRun <- finalRun BotA Submission.submission (baselineBot baseline)
      putStrLn =<< case submissionRun of
        Left limit -> pure (limitLine "submission" limit)
        Right submissionResult -> do
          baselineRun <- finalRun BotB (baselineBot baseline) Submission.submission
          pure $ case baselineRun of
            Left limit -> limitLine "baseline" limit
            Right baselineResult -> resultLine submissionResult baselineResult
    _ -> ioError (userError "invalid runner arguments")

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

-- | @OSGT_MATCH_V3 ok ACTION-A ACTION-B PAYOFF-A PAYOFF-B CALLS-A CALLS-B@,
-- where A is the submission and B the baseline.
resultLine :: FinalRunResult -> FinalRunResult -> String
resultLine resultA resultB =
  unwords
    [ "OSGT_MATCH_V3 ok"
    , show (finalRunAction resultA)
    , show (finalRunAction resultB)
    , show payoffA
    , show payoffB
    , show (finalRunSimulateCalls resultA)
    , show (finalRunSimulateCalls resultB)
    ]
  where
    (payoffA, payoffB) = payoff (finalRunAction resultA) (finalRunAction resultB)

-- | @OSGT_MATCH_V3 simulation_limit RUN@, where RUN is @submission@ or
-- @baseline@: the final bot run that went over the simulate-call limit.
limitLine :: String -> SimulateCallLimitExceeded -> String
limitLine run _ = "OSGT_MATCH_V3 simulation_limit " ++ run
