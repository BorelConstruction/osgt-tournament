module Main (main) where

import Match (MatchConfig (..), runMatch)
import qualified SubmissionA
import qualified SubmissionB

main :: IO ()
main = do
  result <-
    runMatch
      MatchConfig
        { matchSimulationDepth = 2
        , matchSeedA = 20260926
        , matchSeedB = 20260927
        }
      SubmissionA.submission
      SubmissionB.submission
  putStrLn "SubmissionA vs SubmissionB"
  print result
