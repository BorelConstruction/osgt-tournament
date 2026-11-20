module DevelopmentSuite
  ( DevelopmentMatch (..)
  , developmentBaselineSetName
  , developmentBotSeedHex
  , developmentDepthSeedHex
  , developmentMatches
  , developmentRepetitionsPerBaseline
  , developmentSeeds
  , developmentSimulateCallLimit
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

-- | Names the suite's schedule, seeds, and settings. The name has no version
-- number while the design is still changing; the git commit identifies the
-- exact suite. Numbering will start at version 1 once the design is settled.
developmentBaselineSetName :: String
developmentBaselineSetName = "development"

developmentRepetitionsPerBaseline :: Int
developmentRepetitionsPerBaseline = 10

developmentSimulationDepthStopProbability :: Rational
developmentSimulationDepthStopProbability = 1 % 5

-- | The most simulate calls one final bot run may make. It is far above what
-- a strategy that does not multiply its simulations needs: a chain of
-- simulations makes four calls on average at stop probability 1/5. A run
-- whose simulations multiply reaches it quickly, so the limit rather than the
-- match's wall-clock timeout ends such runs. Model-facing output does not
-- report the value.
developmentSimulateCallLimit :: Int
developmentSimulateCallLimit = 100000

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
