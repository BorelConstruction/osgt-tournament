module Baselines
  ( BaselineName (..)
  , Baseline (..)
  , baselineNameText
  , baselines
  , cooperateBot
  , defectBot
  , fairBot
  , coinTossBot
  ) where

import Game (Action (C, D))
import Randomness (uniform)
import Simulation (simulate)
import Strategy (Bot, bot)

-- | Stable identifiers for the public development baselines.
data BaselineName
  = Cooperate
  | Defect
  | Fair
  | CoinToss
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | A named repository-provided bot available to the baseline runner.
data Baseline = Baseline
  { baselineName :: !BaselineName
  , baselineBot :: Bot
  }

baselineNameText :: BaselineName -> String
baselineNameText Cooperate = "cooperate"
baselineNameText Defect = "defect"
baselineNameText Fair = "fair"
baselineNameText CoinToss = "coin_toss"

-- | The order is part of the development suite's stable match schedule.
-- Append new baselines rather than reordering existing entries.
baselines :: [Baseline]
baselines =
  [ Baseline Cooperate cooperateBot
  , Baseline Defect defectBot
  , Baseline Fair fairBot
  , Baseline CoinToss coinTossBot
  ]

cooperateBot :: Bot
cooperateBot = bot (const (pure C))

defectBot :: Bot
defectBot = bot (const (pure D))

-- | Copy the opponent's action when simulation is available. Cooperate at
-- the depth cutoff so mutual FairBot simulation resolves to cooperation.
fairBot :: Bot
fairBot = bot $ \opponent -> do
  simulatedAction <- simulate opponent fairBot
  case simulatedAction of
    Nothing -> pure C
    Just action -> pure action

coinTossBot :: Bot
coinTossBot = bot $ \_ -> do
  outcome <- uniform 2
  pure (if outcome == 0 then C else D)
