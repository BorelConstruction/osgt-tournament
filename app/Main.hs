module Main (main) where

import Data.Ratio ((%))
import Match
  ( MatchConfig (..)
  , MatchId (..)
  , TournamentSeeds (..)
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  , runMatch
  )
import qualified SubmissionA
import qualified SubmissionB

main :: IO ()
main = do
  tournamentSeeds <-
    either (ioError . userError) pure exampleTournamentSeeds
  result <-
    runMatch
      tournamentSeeds
      MatchConfig
        { matchId = MatchId 1
        , matchSimulationDepthStopProbability = 1 % 3
        , matchSimulateCallLimit = 100000
        }
      SubmissionA.submission
      SubmissionB.submission
  putStrLn "SubmissionA vs SubmissionB"
  print result

-- These fixed public seeds make the example produce the same result each time.
-- Do not use them in a real tournament. For a real tournament, generate random
-- seeds after you stop accepting or changing submissions. Keep the seeds
-- secret until the tournament and all related tests finish.
exampleTournamentSeeds :: Either String TournamentSeeds
exampleTournamentSeeds =
  TournamentSeeds
    <$> parseDepthMasterSeedHex
      "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
    <*> parseBotMasterSeedHex
      "202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f"
