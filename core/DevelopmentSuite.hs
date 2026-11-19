module DevelopmentSuite
  ( DevelopmentMatch (..)
  , developmentBaselineSetVersion
  , developmentBotSeedHex
  , developmentDepthSeedHex
  , developmentMatches
  , developmentRepetitionsPerBaseline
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

data DevelopmentMatch = DevelopmentMatch
  { developmentMatchBaseline :: !BaselineName
  , developmentMatchRepetition :: !Int
  , developmentMatchId :: !MatchId
  }
  deriving (Eq, Show)

-- | Names the suite's fixed schedule, seeds, and settings. Version 5 replaced
-- the single depth sampled for each match with a stop decision at every
-- simulate call (randomness format v2). The schedule, seeds, and stop
-- probability are unchanged, but the results differ from version 4.
developmentBaselineSetVersion :: String
developmentBaselineSetVersion = "development-v5"

developmentRepetitionsPerBaseline :: Int
developmentRepetitionsPerBaseline = 10

developmentSimulationDepthStopProbability :: Rational
developmentSimulationDepthStopProbability = 1 % 5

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

-- Each baseline owns a permanent block of ten IDs. The submission is always A;
-- append new registry entries rather than reordering existing ones.
developmentMatches :: [DevelopmentMatch]
developmentMatches = concatMap matchesForBaseline (zip [0 ..] baselines)
  where
    matchesForBaseline (baselineIndex, baseline) =
      [ DevelopmentMatch
          { developmentMatchBaseline = baselineName baseline
          , developmentMatchRepetition = repetition
          , developmentMatchId =
              MatchId
                ( matchIdentifier
                    baselineIndex
                    repetition
                )
          }
      | repetition <- [1 .. developmentRepetitionsPerBaseline]
      ]

    matchIdentifier :: Int -> Int -> Word64
    matchIdentifier baselineIndex repetition =
      fromIntegral
        ( baselineIndex * developmentRepetitionsPerBaseline
            + repetition
        )

requireBuiltInSeed :: Either String value -> value
requireBuiltInSeed (Right value) = value
requireBuiltInSeed (Left message) =
  error ("invalid built-in development seed: " ++ message)
