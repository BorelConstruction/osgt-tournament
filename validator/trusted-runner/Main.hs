module Main (main) where

import Baselines (Baseline (..), baselineNameText, baselines)
import Data.List (find)
import Data.Word (Word64)
import DevelopmentSuite
  ( developmentSeeds
  , developmentSimulationDepthStopProbability
  )
import Match
  ( MatchConfig (..)
  , MatchId (..)
  , MatchResult (..)
  , runMatch
  )
import qualified Submission
import System.Environment (getArgs)
import Text.Read (readMaybe)

-- This module is copied into the isolated build directory after Submission.hs
-- is removed. Keep its output protocol synchronized with parseChildResult.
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
              }
      result <-
        runMatch
          developmentSeeds
          config
          Submission.submission
          (baselineBot baseline)
      putStrLn (renderResult result)
    _ -> ioError (userError "invalid trusted runner arguments")

requireBaseline :: String -> IO Baseline
requireBaseline label =
  case find ((== label) . baselineNameText . baselineName) baselines of
    Just baseline -> pure baseline
    Nothing -> ioError (userError "unknown trusted baseline")

requireMatchId :: String -> IO Word64
requireMatchId encoded =
  case readMaybe encoded of
    Just identifier -> pure identifier
    Nothing -> ioError (userError "invalid trusted match ID")

renderResult :: MatchResult -> String
renderResult result =
  unwords
    [ "OSGT_MATCH_V1"
    , show (matchSampledSimulationDepth result)
    , show (matchActionA result)
    , show (matchActionB result)
    , show (matchPayoffA result)
    , show (matchPayoffB result)
    ]
