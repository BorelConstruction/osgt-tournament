module DevelopmentSuite
  ( SubmissionPosition (..)
  , DevelopmentMatch (..)
  , developmentBaselineSetVersion
  , developmentBotSeedHex
  , developmentDepthSeedHex
  , developmentMatches
  , developmentRepetitionsPerPosition
  , developmentSeeds
  , developmentSimulationDepthStopProbability
  ) where

import Baselines (Baseline (baselineName), BaselineName, baselines)
import Data.Ratio ((%))
import Data.Word (Word64)
import TournamentSeeds
  ( MatchId (..)
  , TournamentSeeds (..)
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  )

data SubmissionPosition
  = SubmissionA
  | SubmissionB
  deriving (Eq, Ord, Show)

data DevelopmentMatch = DevelopmentMatch
  { developmentMatchBaseline :: !BaselineName
  , developmentMatchSubmissionPosition :: !SubmissionPosition
  , developmentMatchRepetition :: !Int
  , developmentMatchId :: !MatchId
  }
  deriving (Eq, Show)

developmentBaselineSetVersion :: String
developmentBaselineSetVersion = "development-v1"

developmentRepetitionsPerPosition :: Int
developmentRepetitionsPerPosition = 10

developmentSimulationDepthStopProbability :: Rational
developmentSimulationDepthStopProbability = 1 % 3

-- These public development seeds make every baseline call repeat the same
-- samples. They must never be reused for held-out or tournament matches.
developmentDepthSeedHex :: String
developmentDepthSeedHex =
  "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

developmentBotSeedHex :: String
developmentBotSeedHex =
  "202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f"

developmentSeeds :: TournamentSeeds
developmentSeeds =
  TournamentSeeds
    { tournamentDepthMasterSeed =
        requireBuiltInSeed
          (parseDepthMasterSeedHex developmentDepthSeedHex)
    , tournamentBotMasterSeed =
        requireBuiltInSeed
          (parseBotMasterSeedHex developmentBotSeedHex)
    }

-- Each baseline owns a permanent block of twenty IDs: ten with the submission
-- as A, then ten as B. Append new registry entries; never reorder old ones.
developmentMatches :: [DevelopmentMatch]
developmentMatches = concatMap matchesForBaseline (zip [0 ..] baselines)
  where
    matchesForBaseline (baselineIndex, baseline) =
      matchesAtPosition baselineIndex baseline SubmissionA 0
        ++ matchesAtPosition
          baselineIndex
          baseline
          SubmissionB
          developmentRepetitionsPerPosition

    matchesAtPosition baselineIndex baseline position positionOffset =
      [ DevelopmentMatch
          { developmentMatchBaseline = baselineName baseline
          , developmentMatchSubmissionPosition = position
          , developmentMatchRepetition = repetition
          , developmentMatchId =
              MatchId
                ( matchIdentifier
                    baselineIndex
                    positionOffset
                    repetition
                )
          }
      | repetition <- [1 .. developmentRepetitionsPerPosition]
      ]

    matchIdentifier :: Int -> Int -> Int -> Word64
    matchIdentifier baselineIndex positionOffset repetition =
      fromIntegral
        ( baselineIndex * matchesPerBaseline
            + positionOffset
            + repetition
        )

    matchesPerBaseline = 2 * developmentRepetitionsPerPosition

requireBuiltInSeed :: Either String value -> value
requireBuiltInSeed (Right value) = value
requireBuiltInSeed (Left message) =
  error ("invalid built-in development seed: " ++ message)
